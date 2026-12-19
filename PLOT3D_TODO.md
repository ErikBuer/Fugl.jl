# 3D plot: placed patterns + GPU rendering

## 0. Benchmark
- [x] 204k-tri sphere: CPU path 42 ms/frame (project+sort+mesh, before upload); GPU path ~3 ms CPU (hash + bounds)

## 1. Patterns in the world (CPU pipeline, exports work)
- [x] `Frame3` (origin + rotation; yaw/pitch/roll ctor; composition; apply to point/direction)
- [x] `PlacedPatternElement <: AbstractPlot3Element`: values(θ,φ), frame, size (world radius at r_max), r_min/r_max
- [x] Pattern cull / null colouring / cut faces (reimplemented in geometry form — PatternPlot still has its own copy)
- [x] `frame` on Mesh3Element
- [x] `frame` on Line3/Scatter3/Vector3 (arrow origins moved, vectors turned); demo has a beam-peak and a heading arrow
- [x] Demo: test/vehicle_pattern_demo.jl
- [x] Tests: test/test_plot3_scene.jl

## 2. GPU path (GLBackend)
- [x] `Plot3Geometry` (data-space tris + anchored edges), cached by content hash (`plot3_content_hash`)
- [x] GL: persistent VAOs keyed by hash; camera as uniforms; lighting + winding cull in shader; depth buffer; via `custom_draw`
- [x] Vector backends: CPU `project_plot3_geometry!` + stable sort
- [x] CLAUDE.md
- [x] SurfaceElement on geometry; Scatter3/Line3/Vector3 keep their screen primitives, drawn in the GPU depth pass at their own depth (as the CPU sorts them) — mixed plots stay on the GPU; nothing on screen falls back now
- [ ] True geometry for Scatter3 (instanced billboards), Line3/Vector3 (segments widened in the shader, dashes) — only if their per-frame CPU projection shows up in a profile
- [x] Globe as a layer inside the depth pass: drawn first, per-vertex depth; markers/lines pulled toward the viewer by their own radius so one on the surface is not cut into
- [x] Anti-aliased edges: smoothstep across the widened quad in the edge shader
- [ ] Anti-aliased silhouettes (facet outlines against the background): MSAA on the cache framebuffer, if they bother
- [x] PatternPlot itself on the geometry path: one shell builder (`push_pattern_shell!`) for it and PlacedPatternElement; depth-buffered on screen, graticule/arrows as screen primitives
- [ ] Bounds + content hash are O(n) per frame (~3 ms at 200k tris) — cache per content if it matters
- [ ] Per-frame SurfacePlot render-cache key uses Base.hash (identity) → re-renders every frame when elements are rebuilt

## 3. Export budget
- [x] `PLOT3_VECTOR_TRIANGLE_BUDGET` (150 000) for SVG/PDF; above it a per-element cap by water-filling (small elements untouched), vertex-clustering decimation, warning per export
- [ ] Clustering can flip thin slivers (then culled from the wrong side) — quadric edge collapse if that shows up
- [ ] Scatter/line/arrow elements are not counted or reduced by the export budget (small in practice)

## 4. Translucency
- [x] Opaque pass (writing depth), then translucent: per element, triangles re-sorted far to near each draw, depth write off, per-pixel test against the opaque depth; elements by mean depth, translucent screen primitives between them
- [x] `alpha` on PlacedPatternElement
- [x] Interpenetrating translucent elements: all elements' translucent triangles sorted together in one array (two patterns crossing lost their seam when sorted as wholes)
- [ ] Two translucent triangles that themselves cross are in one order or the other — weighted blended OIT if that shows up
- [ ] SVG/PDF: each triangle is stroked in its own colour to hide anti-aliasing seams, which doubles a translucent facet's alpha along its edges (visible as a faint grid)

## Later
- [ ] A long screen primitive (line segment, arrow-shaft piece) is flat at one depth: near a globe's limb a ground-level line can be partly hidden
