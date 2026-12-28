"""
Drawing a 3D plot's geometry on the GPU: the triangles and edges of `Plot3Geometry`, uploaded once
per content and kept, projected by the vertex shader from the camera each frame, with a depth
buffer deciding what hides what.

The camera is uniforms only — the same arithmetic as `surface_cube_point`,
`surface_project_cube` and `surface_depth_cube`, on the GPU — so turning a plot of a million
triangles uploads nothing. Lighting and back-face culling are `plot3_facet_shade` and
`project_plot3_geometry!`'s rule again, per fragment: change them together.

Edges are quads widened in screen space by the vertex shader (a GL line has no width in a core
profile) — by their width and the anti-aliasing fade beyond it, which the fragment shader turns into
coverage across the line (`anti_aliasing_width_points`), as the 2D lines do — drawn after the triangles pulled toward the viewer by `PLOT3_EDGE_DEPTH_BIAS`, so an edge
on its own facet wins the depth test against it. (A polygon offset does not: it goes by the slope of
the quad, which is drawn facing the screen, not by the facet's.)
"""

const plot3_camera_uniforms = """
uniform mat4 projection;
uniform vec3 box_scale;    // data to box: box = position * box_scale + box_offset
uniform vec3 box_offset;
uniform vec3 axis_right;
uniform vec3 axis_up;
uniform vec3 axis_view;
uniform vec2 center;
uniform float scale;
uniform float depth_range;

vec3 to_box(vec3 position) { return position * box_scale + box_offset; }
vec2 to_screen(vec3 box) { return center + scale * vec2(dot(box, axis_right), -dot(box, axis_up)); }
float to_depth(vec3 box) { return -dot(box, axis_view) / depth_range; }
"""

const plot3_triangle_vertex_shader = (ModernGL.GL_VERTEX_SHADER, """
#version 330 core
in vec3 position;
in vec3 normal;
in vec4 color;
in float cull;
""" * plot3_camera_uniforms * """
flat out vec4 v_color;
flat out vec3 v_normal;
flat out float v_cull;

void main() {
    vec3 box = to_box(position);
    gl_Position = projection * vec4(to_screen(box), 0.0, 1.0);
    gl_Position.z = to_depth(box) * gl_Position.w;
    v_color = color;
    // A normal goes through the inverse transpose of the data-to-box scaling.
    v_normal = normal / box_scale;
    v_cull = cull;
}
""")

const plot3_triangle_fragment_shader = GL.frag"""
#version 330 core
flat in vec4 v_color;
flat in vec3 v_normal;
flat in float v_cull;

uniform vec3 axis_view;
uniform vec3 light;
uniform float shading;

out vec4 FragColor;

void main() {
    float shade = 1.0;
    float len = length(v_normal);
    if (len > 0.0) {
        vec3 n = v_normal / len;
        if (v_cull > 0.5 && dot(n, axis_view) < 0.0) discard;
        if (shading > 0.0) shade = (1.0 - shading) + shading * clamp(abs(dot(n, light)), 0.0, 1.0);
    }
    FragColor = vec4(v_color.rgb * shade, v_color.a);
}
"""

const plot3_edge_vertex_shader = (ModernGL.GL_VERTEX_SHADER, """
#version 330 core
in vec3 position;
in vec3 other;     // the edge's other end
in vec3 normal;    // its facet's, data space
in float side;     // which side of the edge this corner is on
in float width;
in vec4 color;
uniform float edge_bias;
uniform float anti_aliasing;   // half-width of the fade, in points
""" * plot3_camera_uniforms * """
out vec4 v_color;
out float v_across;    // points from the edge's centre line, signed
out float v_half;      // the line's own half-width

void main() {
    vec3 box = to_box(position);
    vec2 a = to_screen(box);
    vec2 b = to_screen(to_box(other));
    vec2 along = b - a;
    float len = length(along);
    vec2 across = len > 0.0 ? vec2(-along.y, along.x) / len : vec2(0.0);
    // Widened by the fade beyond the line's own half-width, so the fade is drawn outside it rather
    // than eating into a hairline.
    float half_width = max(0.25, width * 0.5);
    float reach = half_width + anti_aliasing;
    vec2 offset = across * side * reach;
    vec2 screen = a + offset;

    // The corner is moved off the edge across the facet, so it takes the facet's depth there rather
    // than the edge's: on a facet seen at a slant the two differ by more than any fixed bias, and the
    // edge would come out dashed. Box (r, u, v) under a screen move (ox, oy) is (ox, -oy) / scale
    // along r and u, and the facet's plane gives the change along v.
    float along_view = 0.0;
    vec3 n = normal / box_scale;
    float facing = dot(n, axis_view);
    if (abs(facing) > 1e-3 * length(n)) {
        along_view = -(dot(n, axis_right) * offset.x - dot(n, axis_up) * offset.y) / (scale * facing);
    }
    gl_Position = projection * vec4(screen, 0.0, 1.0);
    // Then pulled toward the viewer a little, so the edge wins against its own facet.
    gl_Position.z = (to_depth(box) - along_view / depth_range - edge_bias) * gl_Position.w;
    v_color = color;
    v_across = side * reach;
    v_half = half_width;
}
""")

const plot3_edge_fragment_shader = GL.frag"""
#version 330 core
in vec4 v_color;
in float v_across;
in float v_half;
uniform float anti_aliasing;
out vec4 FragColor;
void main() {
    // Coverage across the line: full inside its half-width, falling off over the fade either side
    // of its border. A line thinner than the fade comes out fainter rather than wider, which is what
    // a hairline covering part of a pixel should do.
    float alpha = 1.0;
    if (anti_aliasing > 0.0) {
        alpha = 1.0 - smoothstep(v_half - anti_aliasing, v_half + anti_aliasing, abs(v_across));
    }
    if (alpha <= 0.0) discard;
    FragColor = vec4(v_color.rgb, v_color.a * alpha);
}
"""

"""
Box coordinates are `depth_range` deep in clip space: data inside the plot's ranges is within one
unit of the box's centre, so four leaves room for what a frame puts outside them before the near
and far planes clip it.
"""
const PLOT3_DEPTH_RANGE = 4.0f0

"""
How far an edge is pulled toward the viewer beyond its facet's plane, in clip depth: a ten-thousandth
of the box, well under anything drawn and well over the depth buffer's resolution.
"""
const PLOT3_EDGE_DEPTH_BIAS = 1.0f-4 / PLOT3_DEPTH_RANGE

# What an element without geometry draws (`collect_plot3_primitives!`: markers, lines, arrows) —
# already projected, each primitive flat at the one depth the CPU sort would have put it at.
const plot3_screen_vertex_shader = GL.vert"""
#version 330 core
in vec2 position;
in float depth;
in vec4 color;
uniform mat4 projection;
uniform float depth_range;
out vec4 v_color;
void main() {
    gl_Position = projection * vec4(position, 0.0, 1.0);
    gl_Position.z = -depth / depth_range * gl_Position.w;
    v_color = color;
}
"""

const plot3_screen_fragment_shader = GL.frag"""
#version 330 core
in vec4 v_color;
out vec4 FragColor;
void main() { FragColor = v_color; }
"""

const plot3_triangle_prog = Ref{GL.Program}()
const plot3_screen_prog = Ref{GL.Program}()
const plot3_edge_prog = Ref{GL.Program}()

"""Compile the 3D plot's shaders — with the plot shaders, on every new context."""
function initialize_plot3_shaders()
    plot3_triangle_prog[] = GL.Program(plot3_triangle_vertex_shader, plot3_triangle_fragment_shader)
    plot3_edge_prog[] = GL.Program(plot3_edge_vertex_shader, plot3_edge_fragment_shader)
    plot3_screen_prog[] = GL.Program(plot3_screen_vertex_shader, plot3_screen_fragment_shader)
    # The vertex arrays belonged to the context that went.
    empty!(PLOT3_GPU_MESHES)
    empty!(PLOT3_TRANSLUCENT_SCENES)
    return nothing
end


"""A translucent triangle list as the triangle shader reads it, kept on the CPU: three vertices each."""
struct Plot3TriangleVertices
    positions::Vector{Point3f}
    normals::Vector{Vec3f}
    colors::Vector{Vec4{Float32}}
    cull::Vector{Float32}
end

"""
One element's geometry on the GPU, split by opacity. The opaque triangles and their edges are drawn
as uploaded, writing depth. The translucent triangles are kept as vertex data with their centres
(data space): every translucent element of a draw goes into one indexed array
(`plot3_translucent_scene`), sorted together back to front every draw. Their edges stay the
element's own.
"""
mutable struct Plot3GpuMesh
    triangles::Union{Nothing,GL.VertexArray}
    edges::Union{Nothing,GL.VertexArray}
    translucent::Plot3TriangleVertices
    translucent_edges::Union{Nothing,GL.VertexArray}
    translucent_centers::Vector{Point3f}
    last_used::Int
end

const PLOT3_GPU_MESHES = Dict{UInt,Plot3GpuMesh}()
const PLOT3_GPU_USE = Ref(0)

"""How many elements' vertex arrays are kept — as many as their geometry (`PLOT3_GEOMETRY_CACHE_SIZE`)."""
const PLOT3_GPU_MAX_MESHES = PLOT3_GEOMETRY_CACHE_SIZE

function free_plot3_gpu_mesh!(mesh::Plot3GpuMesh)
    for vao in (mesh.triangles, mesh.edges, mesh.translucent_edges)
        vao === nothing || GL.free_vertex_array!(vao)
    end
    mesh.triangles = nothing
    mesh.edges = nothing
    mesh.translucent_edges = nothing
    return nothing
end

"""
The translucent triangles of every element in one draw, in one indexed vertex array: sorted
together, so two shells that pass through each other blend facet by facet where they cross, rather
than one drawn whole over the other. `element` says whose each triangle is.
"""
mutable struct Plot3TranslucentScene
    vertices::GL.VertexArray
    centers::Vector{Point3f}
    element::Vector{Int32}
    last_used::Int
end

const PLOT3_TRANSLUCENT_SCENES = Dict{UInt,Plot3TranslucentScene}()

"""
How many combinations of translucent elements are kept uploaded together.
"""
const PLOT3_MAX_TRANSLUCENT_SCENES = 8

"""
Forget every vertex array without deleting: their context is gone (`clear_texture_cache!`).
"""
function clear_plot3_gpu_meshes!()
    empty!(PLOT3_GPU_MESHES)
    empty!(PLOT3_TRANSLUCENT_SCENES)
    return nothing
end

"""
The triangles given (indices into `geometry`) as the shader reads them: three vertices each, every
one carrying its triangle's normal (unit, data space), colour and cull flag.
"""
function plot3_triangle_vertices(geometry::Plot3Geometry, triangles::AbstractVector{Int})::Plot3TriangleVertices
    count = length(triangles)
    positions = Vector{Point3f}(undef, 3 * count)
    normals = Vector{Vec3f}(undef, 3 * count)
    colors = Vector{Vec4{Float32}}(undef, 3 * count)
    cull = Vector{Float32}(undef, 3 * count)
    for (slot, triangle) in enumerate(triangles)
        base = 3 * slot - 2
        source = 3 * triangle - 2
        normal = plot3_unit_normal(geometry, triangle)
        flag = geometry.cull[triangle] ? 1.0f0 : 0.0f0
        for corner in 0:2
            positions[base+corner] = geometry.positions[source+corner]
            normals[base+corner] = normal
            colors[base+corner] = geometry.colors[triangle]
            cull[base+corner] = flag
        end
    end
    return Plot3TriangleVertices(positions, normals, colors, cull)
end

"""
Triangle vertices uploaded; `indexed` draws them by an index buffer, in an order
`GL.update_indices!` can change.
"""
function plot3_triangle_vertex_array(vertices::Plot3TriangleVertices; indexed::Bool=false)::Union{Nothing,GL.VertexArray}
    count = length(vertices.positions) ÷ 3
    count == 0 && return nothing
    buffers = GL.generate_buffers(plot3_triangle_prog[];
        position=vertices.positions, normal=vertices.normals, color=vertices.colors, cull=vertices.cull)
    indexed || return GL.VertexArray(buffers)
    return GL.VertexArray(buffers, plot3_triangle_faces(1:count))
end

plot3_triangle_vertex_array(geometry::Plot3Geometry, triangles::AbstractVector{Int}; indexed::Bool=false) =
    plot3_triangle_vertex_array(plot3_triangle_vertices(geometry, triangles); indexed=indexed)

"""
The index buffer drawing the triangles of a three-vertices-each array in `order`.
"""
plot3_triangle_faces(order::AbstractVector{<:Integer})::Vector{NgonFace{3,UInt32}} =
    [NgonFace{3,UInt32}((UInt32(3 * slot - 3), UInt32(3 * slot - 2), UInt32(3 * slot - 1))) for slot in order]

"""
Whether a colour lets what is behind it through, and so must be drawn after it, sorted.
"""
plot3_translucent(color::Vec4{Float32})::Bool = color[4] < 1.0f0

"""
A triangle's centroid, data space.
"""
function plot3_triangle_center(geometry::Plot3Geometry, triangle::Int)::Point3f
    base = 3 * triangle - 2
    return Point3f((geometry.positions[base] + geometry.positions[base+1] + geometry.positions[base+2]) / 3.0f0)
end

"""
    plot3_translucent_depths(centers, projection) -> depths

The depth each translucent triangle is sorted by: its centre's (`surface_depth_cube`, the CPU
sort's measure), larger nearer. A non-finite centre gets `-Inf32`, first, where it hides nothing.
"""
plot3_translucent_depths(centers::Vector{Point3f}, projection::SurfaceProjection)::Vector{Float32} =
    Float32[
        let depth = surface_depth_cube(projection, surface_cube_point(projection, center...))
            isfinite(depth) ? depth : -Inf32
        end for center in centers
    ]

"""
The order to draw translucent triangles in, far to near by their centres (stable).
"""
plot3_translucent_order(centers::Vector{Point3f}, projection::SurfaceProjection)::Vector{Int} =
    sortperm(plot3_translucent_depths(centers, projection); alg=MergeSort)

"""
A triangle's unit normal in data space, or zero for one with no area.
"""
function plot3_unit_normal(geometry::Plot3Geometry, triangle::Int)::Vec3f
    base = 3 * triangle - 2
    a, b, c = geometry.positions[base], geometry.positions[base+1], geometry.positions[base+2]
    normal = cross(Vec3f(b - a), Vec3f(c - a))
    len = norm(normal)
    return len > 0.0f0 && isfinite(len) ? normal / len : Vec3f(0, 0, 0)
end

"""
The edges given as quads of six vertices, each knowing the other end it is widened against.
"""
function plot3_edge_vertex_array(geometry::Plot3Geometry, edges::AbstractVector{Int})::Union{Nothing,GL.VertexArray}
    count = length(edges)
    count == 0 && return nothing
    position = Vector{Point3f}(undef, 6 * count)
    other = Vector{Point3f}(undef, 6 * count)
    side = Vector{Float32}(undef, 6 * count)
    width = Vector{Float32}(undef, 6 * count)
    color = Vector{Vec4{Float32}}(undef, 6 * count)
    normal = Vector{Vec3f}(undef, 6 * count)
    for (slot_edge, edge) in enumerate(edges)
        a = geometry.edge_positions[2*edge-1]
        b = geometry.edge_positions[2*edge]
        facet_normal = plot3_unit_normal(geometry, Int(geometry.edge_anchors[edge]))
        # Seen from b the edge runs the other way, so its sides swap: (a, +) and (b, −) are one side.
        corners = ((a, b, 1.0f0), (b, a, -1.0f0), (b, a, 1.0f0),
            (b, a, 1.0f0), (a, b, -1.0f0), (a, b, 1.0f0))
        for (index, (this_end, other_end, this_side)) in enumerate(corners)
            slot = 6 * (slot_edge - 1) + index
            position[slot] = this_end
            other[slot] = other_end
            side[slot] = this_side
            width[slot] = geometry.edge_widths[edge]
            color[slot] = geometry.edge_colors[edge]
            normal[slot] = facet_normal
        end
    end
    buffers = GL.generate_buffers(plot3_edge_prog[];
        position=position, other=other, normal=normal, side=side, width=width, color=color)
    return GL.VertexArray(buffers)
end

"""
The vertex arrays for `geometry`, uploaded the first time its `key` is seen in this context and
kept, the least recently used freed first.
"""
function plot3_gpu_mesh(key::UInt, geometry::Plot3Geometry)::Plot3GpuMesh
    use = (PLOT3_GPU_USE[] += 1)
    mesh = get(PLOT3_GPU_MESHES, key, nothing)
    if mesh !== nothing
        mesh.last_used = use
        return mesh
    end
    if length(PLOT3_GPU_MESHES) >= PLOT3_GPU_MAX_MESHES
        oldest = argmin(key -> PLOT3_GPU_MESHES[key].last_used, keys(PLOT3_GPU_MESHES))
        free_plot3_gpu_mesh!(PLOT3_GPU_MESHES[oldest])
        delete!(PLOT3_GPU_MESHES, oldest)
    end
    translucent = [plot3_translucent(color) for color in geometry.colors]
    opaque_triangles = findall(!, translucent)
    translucent_triangles = findall(translucent)
    # An edge goes with its triangle: drawn in the opaque pass, or after its translucent element.
    edge_translucent = [translucent[anchor] for anchor in geometry.edge_anchors]
    centers = [plot3_triangle_center(geometry, triangle) for triangle in translucent_triangles]
    mesh = Plot3GpuMesh(plot3_triangle_vertex_array(geometry, opaque_triangles),
        plot3_edge_vertex_array(geometry, findall(!, edge_translucent)),
        plot3_triangle_vertices(geometry, translucent_triangles),
        plot3_edge_vertex_array(geometry, findall(edge_translucent)),
        centers, use)
    PLOT3_GPU_MESHES[key] = mesh
    return mesh
end

"""
The translucent triangles of `meshes` (with their `keys`) uploaded as one indexed array, the first
time this combination is drawn in this context and kept, the least recently used freed first.
`nothing` when none has any.
"""
function plot3_translucent_scene(keys::Vector{UInt}, meshes::Vector{Plot3GpuMesh})::Union{Nothing,Plot3TranslucentScene}
    members = [index for index in eachindex(meshes) if !isempty(meshes[index].translucent_centers)]
    isempty(members) && return nothing
    scene_key = hash(:plot3_translucent_scene, hash(keys[members], hash(members)))
    use = PLOT3_GPU_USE[]
    scene = get(PLOT3_TRANSLUCENT_SCENES, scene_key, nothing)
    if scene !== nothing
        scene.last_used = use
        return scene
    end
    if length(PLOT3_TRANSLUCENT_SCENES) >= PLOT3_MAX_TRANSLUCENT_SCENES
        oldest = argmin(key -> PLOT3_TRANSLUCENT_SCENES[key].last_used, Base.keys(PLOT3_TRANSLUCENT_SCENES))
        GL.free_vertex_array!(PLOT3_TRANSLUCENT_SCENES[oldest].vertices)
        delete!(PLOT3_TRANSLUCENT_SCENES, oldest)
    end
    parts = [meshes[index].translucent for index in members]
    vertices = Plot3TriangleVertices(reduce(vcat, [part.positions for part in parts]),
        reduce(vcat, [part.normals for part in parts]), reduce(vcat, [part.colors for part in parts]),
        reduce(vcat, [part.cull for part in parts]))
    centers = reduce(vcat, [meshes[index].translucent_centers for index in members])
    element = reduce(vcat, [fill(Int32(index), length(meshes[index].translucent_centers)) for index in members])
    scene = Plot3TranslucentScene(plot3_triangle_vertex_array(vertices; indexed=true), centers, element, use)
    PLOT3_TRANSLUCENT_SCENES[scene_key] = scene
    return scene
end

"""
    plot3_translucent_events(sorted_depths, primitive_depths, edge_depths) -> events

Where, in the far-to-near run of translucent triangles (their `sorted_depths`), the other
translucent things go: `(after, kind, index)`, drawn once the first `after` triangles are — a
screen primitive (`kind` 1) after the triangles farther than it, an element's edges (`kind` 2)
after the triangles no nearer than its nearest, so after all of its own. In drawing order.
"""
function plot3_translucent_events(sorted_depths::Vector{Float32}, primitive_depths::Vector{Float32},
    edge_depths::Vector{Tuple{Int,Float32}})::Vector{Tuple{Int,Int,Int}}
    events = Tuple{Int,Int,Int}[]
    for (index, depth) in enumerate(primitive_depths)
        push!(events, (searchsortedfirst(sorted_depths, depth) - 1, 1, index))
    end
    for (element, depth) in edge_depths
        push!(events, (searchsortedlast(sorted_depths, depth), 2, element))
    end
    sort!(events; by=event -> event[1], alg=MergeSort)
    return events
end

function set_plot3_camera_uniforms!(program::GL.Program, projection::SurfaceProjection,
    projection_matrix::Mat4{Float32})
    scales = (SURFACE_BOX_SPAN / surface_span(projection.x_range),
        SURFACE_BOX_SPAN / surface_span(projection.y_range),
        projection.z_aspect / surface_span(projection.z_range))
    middles = ((projection.x_range[1] + projection.x_range[2]) / 2.0f0,
        (projection.y_range[1] + projection.y_range[2]) / 2.0f0,
        (projection.z_range[1] + projection.z_range[2]) / 2.0f0)
    GL.gluniform(program, :projection, projection_matrix)
    GL.gluniform(program, :box_scale, Vec3f(scales...))
    GL.gluniform(program, :box_offset, Vec3f((-middles[1] * scales[1]), (-middles[2] * scales[2]), (-middles[3] * scales[3])))
    GL.gluniform(program, :axis_right, Vec3f(projection.right...))
    GL.gluniform(program, :axis_up, Vec3f(projection.up...))
    GL.gluniform(program, :axis_view, Vec3f(projection.view...))
    GL.gluniform(program, :center, Vec2f(projection.center_x, projection.center_y))
    GL.gluniform(program, :scale, projection.scale)
    GL.gluniform(program, :depth_range, PLOT3_DEPTH_RANGE)
    return nothing
end

"""
Screen primitives as one transient vertex array: the triangles `emit_plot3_primitive!` makes of
them, every vertex carrying its primitive's depth. Made each frame — these are the elements that
project as they collect — and freed after the draw.

A marker or a line is drawn as the nearest point of a ball its own size: its depth pulled toward the
viewer by its radius (a disc's, or half a segment's width), `scale` points to the box unit. Flat at
its centre's depth, a marker on a surface — a ground station on a globe — was cut into by every bit
of the surface around it nearer than its centre, which on a curved one is most of it.
"""
function plot3_screen_vertex_array(primitives::AbstractVector{Plot3Primitive}, scale::Float32)::Union{Nothing,GL.VertexArray}
    isempty(primitives) && return nothing
    mesh = take_scratch!(TRIANGLE_MESH_SCRATCH)
    depths = take_scratch!(FLOAT32_SCRATCH)
    for primitive in primitives
        emit_plot3_primitive!(mesh, primitive)
        depth = primitive.depth + plot3_primitive_reach(primitive) / scale
        append!(depths, Iterators.repeated(depth, length(mesh.positions) - length(depths)))
    end
    # Uploading copies them, so they go back to the pools as soon as the vertex array is made.
    vertices = isempty(mesh.indices) ? nothing :
        GL.VertexArray(GL.generate_buffers(plot3_screen_prog[]; position=mesh.positions, depth=depths,
            color=mesh.colors), mesh.indices)
    give_back_scratch!(FLOAT32_SCRATCH, depths)
    give_back_scratch!(TRIANGLE_MESH_SCRATCH, mesh)
    return vertices
end

"""
    draw_plot3_gpu(geometries, screen_primitives, projection, light, shading, x, y, width, height, projection_matrix; layers=[])

Draw `(key, geometry)` pairs with the depth test, over what is already drawn, and with them the
layers and the screen primitives of elements that have no geometry. The target must have a depth
buffer, cleared: the surface plot's cache framebuffer has one for this.

**Opaque first, writing depth**, in this order: the layers (a textured globe), each writing its own
depth per vertex; the opaque triangles; the opaque screen primitives; then the opaque triangles'
edges, which test and do not write.

**Then what is translucent, not writing depth**, so it is hidden by what is opaque in front of it
and hides nothing itself, far to near so each blends over what is behind it:

- every element's translucent triangles together, in one array, re-sorted by their centres every
  draw (`plot3_translucent_depths`) and tested per pixel against the opaque depth — so a
  translucent cone meets an opaque globe where it really meets it, and two translucent shells that
  pass through each other blend facet by facet where they cross, not one drawn whole over the other;
- each element's translucent edges after the last of its own triangles;
- the translucent screen primitives (sorted far to near, as on the CPU) where their depth falls
  among the triangles.

A screen primitive has one depth, as on the CPU, so it is in front of or behind a facet as a whole:
a long arrow shaft through a surface is not cut where it enters. That is what the CPU path does
with it too.
"""
function draw_plot3_gpu(geometries::Vector{Tuple{UInt,Plot3Geometry}},
    screen_primitives::Vector{Plot3Primitive}, projection::SurfaceProjection,
    light::NTuple{3,Float32}, shading::Float32,
    x::Float32, y::Float32, width::Float32, height::Float32, projection_matrix::Mat4{Float32};
    layers::Vector{AbstractPlot3Layer}=AbstractPlot3Layer[])

    (isempty(geometries) && isempty(screen_primitives) && isempty(layers)) && return nothing
    custom_draw(x, y, width, height, projection_matrix) do _
        meshes = [plot3_gpu_mesh(key, geometry) for (key, geometry) in geometries]
        opaque_primitives = take_scratch!(PLOT3_PRIMITIVE_SCRATCH)
        translucent_primitives = take_scratch!(PLOT3_PRIMITIVE_SCRATCH)
        for primitive in screen_primitives
            push!(plot3_translucent(primitive.color) ? translucent_primitives : opaque_primitives, primitive)
        end

        # Uniforms stay with their program, so each is set once and the passes below only bind.
        triangle_program = plot3_triangle_prog[]
        GL.bind(triangle_program)
        set_plot3_camera_uniforms!(triangle_program, projection, projection_matrix)
        GL.gluniform(triangle_program, :light, Vec3f(light...))
        GL.gluniform(triangle_program, :shading, shading)
        edge_program = plot3_edge_prog[]
        GL.bind(edge_program)
        set_plot3_camera_uniforms!(edge_program, projection, projection_matrix)
        GL.gluniform(edge_program, :edge_bias, PLOT3_EDGE_DEPTH_BIAS)
        GL.gluniform(edge_program, :anti_aliasing, anti_aliasing_width_points())
        screen_program = plot3_screen_prog[]
        GL.bind(screen_program)
        GL.gluniform(screen_program, :projection, projection_matrix)
        GL.gluniform(screen_program, :depth_range, PLOT3_DEPTH_RANGE)

        ModernGL.glEnable(ModernGL.GL_DEPTH_TEST)
        ModernGL.glDepthFunc(ModernGL.GL_LEQUAL)
        ModernGL.glDepthMask(ModernGL.GL_TRUE)

        for layer in layers
            draw_plot3_layer(current_backend(), layer, projection_matrix)
        end

        GL.bind(triangle_program)
        for mesh in meshes
            draw_plot3_vertex_array(mesh.triangles)
        end

        draw_plot3_screen_primitives(opaque_primitives, projection.scale)

        # Edges test against the facets but do not write: an edge two facets share is drawn once
        # for each, translucent, and the second copy failing the first's depth here and there by
        # rounding comes out as a dashed line. Both blend, as the CPU path draws them.
        ModernGL.glDepthMask(ModernGL.GL_FALSE)
        GL.bind(edge_program)
        for mesh in meshes
            draw_plot3_vertex_array(mesh.edges)
        end

        draw_plot3_translucent(geometries, meshes, translucent_primitives, projection,
            triangle_program, edge_program)
        give_back_scratch!(PLOT3_PRIMITIVE_SCRATCH, translucent_primitives)
        give_back_scratch!(PLOT3_PRIMITIVE_SCRATCH, opaque_primitives)
    end
    return nothing
end

"""
The translucent pass of `draw_plot3_gpu`: every element's translucent triangles sorted together far
to near and drawn from one array in runs, broken where a translucent screen primitive or an
element's edges fall in that order (`plot3_translucent_events`).
"""
function draw_plot3_translucent(geometries::Vector{Tuple{UInt,Plot3Geometry}}, meshes::Vector{Plot3GpuMesh},
    primitives::Vector{Plot3Primitive}, projection::SurfaceProjection,
    triangle_program::GL.Program, edge_program::GL.Program)

    scene = plot3_translucent_scene(UInt[key for (key, _) in geometries], meshes)
    sorted_depths = Float32[]
    edge_depths = Tuple{Int,Float32}[]
    if scene !== nothing
        depths = plot3_translucent_depths(scene.centers, projection)
        order = sortperm(depths; alg=MergeSort)
        GL.update_indices!(scene.vertices, plot3_triangle_faces(order))
        sorted_depths = depths[order]
        nearest = Dict{Int,Float32}()
        for (element, depth) in zip(scene.element, depths)
            nearest[element] = max(get(nearest, element, -Inf32), depth)
        end
        for (element, depth) in nearest
            meshes[element].translucent_edges === nothing || push!(edge_depths, (element, depth))
        end
        sort!(edge_depths)
    end
    events = plot3_translucent_events(sorted_depths, Float32[primitive.depth for primitive in primitives], edge_depths)

    run = Plot3TranslucentRun(primitives, projection.scale, 0, 0, 1)
    for (after, kind, index) in events
        scene === nothing || draw_translucent_triangles!(run, scene.vertices, triangle_program, after)
        if kind == 1
            run.pending = index
        else
            flush_translucent_primitives!(run)
            GL.bind(edge_program)
            draw_plot3_vertex_array(meshes[index].translucent_edges)
        end
    end
    scene === nothing || draw_translucent_triangles!(run, scene.vertices, triangle_program, length(sorted_depths))
    run.pending = length(primitives)
    flush_translucent_primitives!(run)
    return nothing
end

"""How far `draw_plot3_translucent` has come through the triangles and the screen primitives."""
mutable struct Plot3TranslucentRun
    primitives::Vector{Plot3Primitive}
    scale::Float32
    drawn::Int          # triangles drawn so far
    pending::Int        # primitives drawn so far, or waiting to be (first_pending..pending)
    first_pending::Int
end

"""The primitives waiting to be drawn, drawn."""
function flush_translucent_primitives!(run::Plot3TranslucentRun)
    draw_plot3_screen_primitives(view(run.primitives, run.first_pending:run.pending), run.scale)
    run.first_pending = run.pending + 1
    return nothing
end

"""The sorted triangles up to `upto` drawn, after the primitives waiting in front of them."""
function draw_translucent_triangles!(run::Plot3TranslucentRun, vertices, triangle_program::GL.Program, upto::Int)
    upto > run.drawn || return nothing
    flush_translucent_primitives!(run)
    GL.bind(triangle_program)
    GL.bind(vertices)
    GL.draw(vertices, (run.drawn+1):upto)
    run.drawn = upto
    return nothing
end

"""Draw a kept vertex array with whatever program is bound; nothing for none."""
function draw_plot3_vertex_array(vao::Union{Nothing,GL.VertexArray})
    vao === nothing && return nothing
    GL.bind(vao)
    GL.draw(vao)
    return nothing
end

"""Draw screen primitives through a vertex array made for this draw (`plot3_screen_vertex_array`)."""
function draw_plot3_screen_primitives(primitives::AbstractVector{Plot3Primitive}, scale::Float32)
    screen = plot3_screen_vertex_array(primitives, scale)
    screen === nothing && return nothing
    GL.bind(plot3_screen_prog[])
    with_vao(screen) do
        GL.draw(screen)
    end
    return nothing
end
