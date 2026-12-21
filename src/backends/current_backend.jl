"""
The backends Fugl draws with. A closed set, so that the call a drawing wrapper makes —
`draw_text(current_backend(), …)` — is four calls the compiler knows rather than one it looks up
as the program runs, which is what `juliac --trim` needs. A new backend joins this `Union`.
"""
const SupportedBackend = Union{GLBackend,NullBackend,SVGBackend,PDFBackend}

const CURRENT_BACKEND = Ref{SupportedBackend}(GLBackend())

"""
    current_backend()

The backend that drawing primitives are currently dispatched on: one of the
`SupportedBackend`s.
"""
current_backend() = CURRENT_BACKEND[]
