"""
    CallbackSlot

Where a callback is kept: the callback itself, and a pointer to code that calls it, compiled for
the callback's own type when it is set.

GLFW calls one fixed wrapper per kind of callback (`_KeyCallbackWrapper`, ...), and the wrapper
calls through the slot's pointer. Upstream GLFW.jl keeps the callback as a `Union{Function,Nothing}`
and calls it from the wrapper, which is a call on a value of unknown type: `juliac --trim` cannot
compile it, and a trimmed program would have no code to run when the first key is pressed. Here
the call the wrapper makes has a fixed signature, and the code behind the pointer is compiled where
the callback's type is known — when it is set.

`callback` also keeps the callback alive for as long as GLFW may call it.
"""
struct CallbackSlot
	call::Ptr{Cvoid}
	callback::Any
end

"No callback: the wrapper returns without calling anything."
const NO_CALLBACK = CallbackSlot(C_NULL, nothing)

# Generate code for a global callback
macro callback(ex)
	name, params, args = extractargs(ex)
	ref = Symbol("_", lowercase(name), "_callback")
	esc(quote
		const $ref = Ref{CallbackSlot}(NO_CALLBACK)
		$(callbackcode(name, params, args, :($ref[])))
	end)
end

# Number of callback functions per window
const _window_callback_num = Ref(0)

# Generate code for a window-specific callback
macro windowcallback(ex)
	_window_callback_num[] += 1
	i = _window_callback_num[]
	ref = :(callbacks(window)[$i])
	esc(callbackcode(extractargs(ex)..., ref, [:(window::Window)]))
end

# Generate expression with functions for [un]setting a callback
function callbackcode(
	name,
	callback_params,  # Signature of the C-compatible wrapper function
	callback_args,    # How the wrapper passes arguments to the callback
	callback_ref,     # Persisted reference to the callback's slot
	setter_params=[], # Initial parameter(s) to setter (e.g. window handle)
)
	# Construct function names
	setter = Symbol("Set", name, "Callback")          # SetFooCallback
	libsetter = Expr(:quote, Symbol("glfw", setter))  # glfwSetFooCallback
	wrapper = Symbol('_', name, "CallbackWrapper")    # _FooCallbackWrapper: what GLFW calls
	invoker = Symbol('_', name, "CallbackInvoke")     # _FooCallbackInvoke: call a slot
	caller = Symbol('_', name, "CallbackCall")        # _FooCallbackCall: compiled per callback type

	# Separate names and types of parameters
	callback_param_names = map(paramname, callback_params)
	callback_param_types = map(paramtype, callback_params)
	setter_param_names = map(paramname, setter_params)
	setter_param_types = map(paramtype, setter_params)

	# All glfwSetFooCallbacks currently in use are restricted to the main thread.
	# For reference the current ones are: glfwSetKeyCallback, glfwSetCharCallback, glfwSetCharModsCallback, glfwSetMouseButtonCallback, glfwSetCursorPosCallback, glfwSetCursorEnterCallback, glfwSetScrollCallback, glfwSetDropCallback, glfwSetWindowPosCallback, glfwSetWindowSizeCallback, glfwSetWindowCloseCallback, glfwSetWindowRefreshCallback, glfwSetWindowFocusCallback, glfwSetWindowIconifyCallback, glfwSetWindowMaximizeCallback, glfwSetFramebufferSizeCallback, glfwSetWindowContentScaleCallback, glfwSetJoystickCallback, glfwSetErrorCallback, glfwSetMonitorCallback

	init = name in ("Monitor", "Joystick") ? :(ensure_initialized()) : nothing

	quote
		# Turns GLFW's arguments into the callback's and calls it. A `@cfunction` of this is made
		# for each callback type, in the setter, so the call to `callback` is a known one.
		$caller(callback, $(callback_params...)) = (callback($(callback_args...)); return nothing)

		# Calls what `slot` holds with GLFW's arguments, or nothing when it is empty.
		function $invoker(slot::CallbackSlot, $(callback_param_names...))
			slot.call == C_NULL && return nothing
			ccall(slot.call, Cvoid, (Any, $(callback_param_types...)), slot.callback, $(callback_param_names...))
			return nothing
		end

		# What GLFW calls: one wrapper per kind of callback, passed to GLFW as a `@cfunction`.
		$wrapper($(callback_params...)) = $invoker($callback_ref, $(callback_param_names...))

		# Set the callback function
		function $setter($(setter_params...), callback::F) where {F}
			require_main_thread()
			$init
			old_callback = $callback_ref.callback
			call = @cfunction($caller, Cvoid, (Ref{F}, $(callback_param_types...)))
			$callback_ref = CallbackSlot(call, callback)  # The slot also keeps the callback from being garbage-collected
			cfunptr = @cfunction($wrapper, Cvoid, ($(callback_param_types...),))
			ccall(($libsetter, libglfw), Ptr{Cvoid}, ($(setter_param_types...), Ptr{Cvoid}), $(setter_param_names...), cfunptr)
			return old_callback
		end

		# Unset the callback function
		function $setter($(setter_params...), ::Nothing)
			require_main_thread()
			$init
			ccall(($libsetter, libglfw), Ptr{Cvoid}, ($(setter_param_types...), Ptr{Cvoid}), $(setter_param_names...), C_NULL)
			old_callback = $callback_ref.callback
			$callback_ref = NO_CALLBACK  # Allow former callback function to be garbage-collected
			return old_callback
		end
	end
end

function extractargs(ex)
	before, after = arrowsplit(ex)
	name = string(before.args[1])
	params = before.args[2:end]
	args = isa(after, Expr) ? after.args : map(paramname, params)
	name, params, args
end

function arrowsplit(ex)
	if ex.head == :->
		ex.args[1], ex.args[2].args[2]
	else
		ex, nothing
	end
end

paramname(param_ex) = param_ex.args[1]
paramtype(param_ex) = param_ex.args[2]
