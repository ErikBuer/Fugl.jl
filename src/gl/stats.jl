"""
What the render thread asked of GL since the counters were last reset (`reset_draw_stats!`): draw
calls, program binds and the switches among them, uniforms set, textures bound, buffers made for a
single draw, framebuffer binds, scissor changes, and late flushes — recorded quads drawn just
before another draw call rather than at a bind (`flush_pending_before_draw!`), which should be
none. A frame's numbers are what batching is measured
by. The counters are plain integers bumped on the render thread, cheap enough to stay on.
"""
mutable struct DrawStats
    draws::Int
    program_binds::Int
    program_switches::Int
    uniforms::Int
    texture_binds::Int
    transient_buffers::Int
    framebuffer_binds::Int
    scissor_changes::Int
    late_flushes::Int
    last_program::UInt32
end

const DRAW_STATS = DrawStats(0, 0, 0, 0, 0, 0, 0, 0, 0, 0)

function reset_draw_stats!()
    s = DRAW_STATS
    s.draws = s.program_binds = s.program_switches = s.uniforms = 0
    s.texture_binds = s.transient_buffers = s.framebuffer_binds = s.scissor_changes = s.late_flushes = 0
    s.last_program = 0
    return nothing
end

"""The counters as a named tuple, for printing or comparing."""
draw_stats() = (draws=DRAW_STATS.draws, program_binds=DRAW_STATS.program_binds,
    program_switches=DRAW_STATS.program_switches, uniforms=DRAW_STATS.uniforms,
    texture_binds=DRAW_STATS.texture_binds, transient_buffers=DRAW_STATS.transient_buffers,
    framebuffer_binds=DRAW_STATS.framebuffer_binds, scissor_changes=DRAW_STATS.scissor_changes,
    late_flushes=DRAW_STATS.late_flushes)

@inline count_draw!() = (DRAW_STATS.draws += 1; nothing)
@inline count_uniform!() = (DRAW_STATS.uniforms += 1; nothing)
@inline count_texture_bind!() = (DRAW_STATS.texture_binds += 1; nothing)
@inline count_transient_buffer!() = (DRAW_STATS.transient_buffers += 1; nothing)
@inline count_framebuffer_bind!() = (DRAW_STATS.framebuffer_binds += 1; nothing)
@inline count_scissor_change!() = (DRAW_STATS.scissor_changes += 1; nothing)

@inline function count_program_bind!(id::UInt32)
    s = DRAW_STATS
    s.program_binds += 1
    id != s.last_program && (s.program_switches += 1)
    s.last_program = id
    return nothing
end
