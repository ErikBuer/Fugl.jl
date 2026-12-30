const globe_vertex_shader = GL.vert"""
#version 330 core
layout(location = 0) in vec2 position;
layout(location = 1) in vec2 texcoord;   // (s, t) in the tile: s down its rows, t along its columns
layout(location = 2) in vec2 light;      // the plot's light, and the cosine of the Sun's angle
layout(location = 3) in float depth;     // toward the viewer, as `surface_depth_cube` (0 on a flat map)

out vec2 v_texcoord;
out vec2 v_light;

uniform mat4 projection;
uniform float depth_range;

void main() {
    gl_Position = projection * vec4(position, 0.0, 1.0);
    // The 3D plot's depth pass tests against this (`draw_plot3_gpu`); without a depth test it is unused.
    gl_Position.z = -depth / depth_range * gl_Position.w;
    v_texcoord = texcoord;
    v_light = light;
}
"""

# `globe_sunlit_color` (`globe_element.jl`) is the `sunlit` branch again, for the facets an SVG or PDF
# gets: change both together.
const globe_fragment_shader = GL.frag"""
#version 330 core
in vec2 v_texcoord;
in vec2 v_light;

out vec4 FragColor;

uniform sampler2D day_image;
uniform sampler2D night_image;
uniform vec4 day_window;     // where the tile lies in the texture drawn: offset (s, t), then scale
uniform vec4 night_window;
uniform bool sunlit;
uniform bool has_night;
uniform float alpha;

void main() {
    vec3 day = texture(day_image, day_window.xy + v_texcoord * day_window.zw).rgb;
    vec3 color;
    if (!sunlit) {
        color = day * v_light.x;
    } else {
        vec3 night = has_night ? texture(night_image, night_window.xy + v_texcoord * night_window.zw).rgb : vec3(0.0);
        float cosine = v_light.y;
        float daylight = smoothstep(-0.1, 0.1, cosine);
        float brightness = 0.25 + 0.75 * sqrt(clamp(cosine, 0.0, 1.0));
        color = mix(night, day * brightness, daylight);
    }
    FragColor = vec4(color, alpha);
}
"""

const globe_prog = Ref{GL.Program}()

"""Compile the globe's shader — with the plot shaders, on every new context."""
initialize_globe_shader() = (globe_prog[] = GL.Program(globe_vertex_shader, globe_fragment_shader))

"""
How many tile textures are kept. A tile is 1 350² RGB with its mipmaps, about 7 MB: forty are under
300 MB, and a view needs a handful — the tiles it shows, at the level its resolution calls for.
"""
const GLOBE_MAX_TEXTURES = 40

"""How many landed tiles are uploaded per globe drawn, so a burst of them is spread over frames."""
const GLOBE_UPLOADS_PER_DRAW = 4

# Render-thread state: the textures, when each was last drawn, and what is being read.
const GlobeTexture = GL.Texture{RGB{N0f8},2}
const GLOBE_TEXTURES = Dict{GlobeTileKey,GlobeTexture}()
const GLOBE_TEXTURE_LAST_DRAWN = Dict{GlobeTileKey,Int}()
const GLOBE_DRAW_COUNT = Ref(0)
const GLOBE_LOADING = Set{GlobeTileKey}()
const GLOBE_UNREADABLE = Set{GlobeTileKey}()

# What the reading threads hand over: a tile's pixels, or `nothing` when it could not be read.
const GLOBE_LANDED = Dict{GlobeTileKey,Union{Nothing,Matrix{RGB{N0f8}}}}()
const GLOBE_LANDED_LOCK = ReentrantLock()

"""
Forget every texture — the context they belonged to is gone (called from `clear_texture_cache!`,
which every context's teardown calls). Nothing is deleted: there is nothing left to delete them in.
"""
function clear_globe_textures!()
    empty!(GLOBE_TEXTURES)
    empty!(GLOBE_TEXTURE_LAST_DRAWN)
    empty!(GLOBE_LOADING)
    lock(() -> empty!(GLOBE_LANDED), GLOBE_LANDED_LOCK)
    return nothing
end

"""
    globe_tile_pixels(key) -> Union{Nothing,Matrix{RGB{N0f8}}}

A tile's picture, read without holding up a garbage collection, or `nothing` when it cannot be read.
Safe on any thread.
"""
function globe_tile_pixels(key::GlobeTileKey)::Union{Nothing,Matrix{RGB{N0f8}}}
    path = globe_tile_path(key.tiles, key.level, key.row, key.column)
    try
        pixels = decode_image(gcsafe_read(path))
        pixels === nothing && (log_warning("A globe tile is not a PNG or JPEG picture: " * path); return nothing)
        return Matrix{RGB{N0f8}}(RGB{N0f8}.(pixels))
    catch exception
        log_warning("A globe tile could not be read: " * path, exception)
        return nothing
    end
end

"""Start reading `key` in the background, unless it is loaded, being read, or known to be unreadable."""
function globe_request_tile!(key::GlobeTileKey)
    (haskey(GLOBE_TEXTURES, key) || key in GLOBE_LOADING || key in GLOBE_UNREADABLE) && return
    push!(GLOBE_LOADING, key)
    @spawn_redrawing begin
        pixels = globe_tile_pixels(key)
        lock(() -> (GLOBE_LANDED[key] = pixels), GLOBE_LANDED_LOCK)
        Threads.atomic_add!(PLOT_ASYNC_GENERATION, 1)
    end
    return
end

"""Upload a tile's pixels as a mipmapped texture, or remember that it could not be read."""
function globe_install_tile!(key::GlobeTileKey, pixels::Union{Nothing,Matrix{RGB{N0f8}}})
    delete!(GLOBE_LOADING, key)
    if pixels === nothing
        push!(GLOBE_UNREADABLE, key)
        return
    end
    GLOBE_TEXTURES[key] = GL.Texture(pixels; mipmap=true,
        minfilter=:linear_mipmap_linear, magfilter=:linear,
        x_repeat=:clamp_to_edge, y_repeat=:clamp_to_edge)
    return
end

"""Upload what the reading threads have handed over, a few tiles at a time."""
function globe_upload_landed!()
    landed = lock(GLOBE_LANDED_LOCK) do
        taken = Pair{GlobeTileKey,Union{Nothing,Matrix{RGB{N0f8}}}}[]
        for key in collect(keys(GLOBE_LANDED))
            length(taken) >= GLOBE_UPLOADS_PER_DRAW && break
            push!(taken, key => pop!(GLOBE_LANDED, key))
        end
        isempty(GLOBE_LANDED) || request_redraw!()
        taken
    end
    for (key, pixels) in landed
        globe_install_tile!(key, pixels)
    end
    return
end

"""
    globe_resolve_texture(key, drawn=key) -> Union{Nothing,Tuple{GlobeTexture,Vec4f}}

The texture to draw tile `drawn` with from tile `key` — its own once loaded, until then the nearest
coarser one that is (reading `key` meanwhile) — and the window of it `drawn` covers, `(s, t)` offset
then scale. `drawn` is `key` or a tile inside it: a day tile finer than the night picture goes, drawn
from the night tile that holds it, covers only its own part of that tile — the whole of it was the
night side drawn twice over in every tile, zoomed in. Level 0 is read on the spot when nothing above
`key` is loaded. `nothing` when even that cannot be read.
"""
function globe_resolve_texture(key::GlobeTileKey, drawn::GlobeTileKey=key)::Union{Nothing,Tuple{GlobeTexture,Vec4f}}
    globe_request_tile!(key)
    ancestor = key
    while true
        texture = get(GLOBE_TEXTURES, ancestor, nothing)
        if texture !== nothing
            GLOBE_TEXTURE_LAST_DRAWN[ancestor] = GLOBE_DRAW_COUNT[]
            return (texture, globe_tile_window(drawn, ancestor))
        end
        parent = globe_tile_parent(ancestor)
        if parent === nothing
            # Nothing loaded above it: level 0 now, on this thread — two small tiles, once.
            ancestor in GLOBE_UNREADABLE && return nothing
            delete!(GLOBE_LOADING, ancestor)
            globe_install_tile!(ancestor, globe_tile_pixels(ancestor))
            haskey(GLOBE_TEXTURES, ancestor) || return nothing
            continue
        end
        ancestor = parent
    end
end

"""
    globe_tile_window(drawn, ancestor) -> Vec4f

Where tile `drawn` lies in tile `ancestor` — the same tile or one covering it, of any tile set, all
sets sharing one grid — as the `(s, t)` offset and the scale its own texture coordinates take there.
"""
function globe_tile_window(drawn::GlobeTileKey, ancestor::GlobeTileKey)::Vec4f
    levels_up = drawn.level - ancestor.level
    scale = 1.0f0 / 2^levels_up
    return Vec4f((drawn.row - ancestor.row * 2^levels_up) * scale,
        (drawn.column - ancestor.column * 2^levels_up) * scale, scale, scale)
end

"""
The night tile covering day tile `key`: the same place at the same level, or at the night set's
finest where it has fewer levels.
"""
function globe_night_key(key::GlobeTileKey, night::GlobeTileSet)::GlobeTileKey
    level = min(key.level, night.levels - 1)
    shift = key.level - level
    return GlobeTileKey(night, level, key.row >> shift, key.column >> shift)
end

"""Delete the least recently drawn textures beyond `GLOBE_MAX_TEXTURES`, never level 0 nor one just drawn."""
function globe_evict!()
    excess = length(GLOBE_TEXTURES) - GLOBE_MAX_TEXTURES
    excess > 0 || return
    candidates = [key for key in keys(GLOBE_TEXTURES)
                  if key.level > 0 && get(GLOBE_TEXTURE_LAST_DRAWN, key, 0) < GLOBE_DRAW_COUNT[]]
    sort!(candidates; by=key -> get(GLOBE_TEXTURE_LAST_DRAWN, key, 0))
    for key in Iterators.take(candidates, excess)
        retire!(pop!(GLOBE_TEXTURES, key))
        delete!(GLOBE_TEXTURE_LAST_DRAWN, key)
    end
    return
end

function draw_plot3_layer(::GLBackend, layer::GlobeLayer, projection_matrix::Mat4{Float32})
    globe_upload_landed!()
    GLOBE_DRAW_COUNT[] += 1
    program = globe_prog[]
    for batch in layer.batches
        day = globe_resolve_texture(batch.key)
        day === nothing && continue
        night = layer.sunlit && layer.night !== nothing ?
                globe_resolve_texture(globe_night_key(batch.key, layer.night), batch.key) : nothing

        buffers = GL.generate_buffers(program, position=batch.positions, texcoord=batch.texcoords,
            light=batch.lights, depth=batch.depths)
        vao = GL.VertexArray(buffers, batch.indices)
        GL.bind(program)
        with_vao(vao) do
            GL.gluniform(program, :projection, projection_matrix)
            GL.gluniform(program, :depth_range, PLOT3_DEPTH_RANGE)
            GL.gluniform(program, :day_image, 0, day[1])
            GL.gluniform(program, :day_window, day[2])
            if night !== nothing
                GL.gluniform(program, :night_image, 1, night[1])
                GL.gluniform(program, :night_window, night[2])
            end
            GL.gluniform(program, :has_night, night !== nothing)
            GL.gluniform(program, :sunlit, layer.sunlit)
            GL.gluniform(program, :alpha, layer.alpha)
            GL.draw(vao)
        end
    end
    globe_evict!()
    return nothing
end
