"""
A tile pyramid on disk: where it is, how large its square tiles are [pixels], and how many levels it
has. Immutable and compared by value, so a plot holding one hashes the same every frame.
"""
struct GlobeTileSet
    directory::String
    tile_size::Int
    levels::Int
end

"""Rows and columns of tiles at `level`."""
globe_tile_grid(level::Integer)::Tuple{Int,Int} = (2^level, 2^(level + 1))

"""The angle one tile spans at `level` [rad], the same in latitude and longitude."""
globe_tile_span(level::Integer)::Float64 = π / 2^level

"""Where tile (`row`, `column`) of `level` is — zero-based, row 0 the northernmost."""
globe_tile_path(tiles::GlobeTileSet, level::Integer, row::Integer, column::Integer)::String =
    globe_tile_path(tiles.directory, level, row, column)

globe_tile_path(directory::AbstractString, level::Integer, row::Integer, column::Integer)::String =
    joinpath(directory, "L$(level)", "$(row)_$(column).jpg")

"""
One tile of one level, by its zero-based place in the level's grid. What a texture is cached under,
with the tile set it belongs to.
"""
struct GlobeTileKey
    tiles::GlobeTileSet
    level::Int
    row::Int
    column::Int
end

"""The tile above `key`, one level coarser, that covers it — `nothing` at level 0."""
globe_tile_parent(key::GlobeTileKey)::Union{Nothing,GlobeTileKey} =
    key.level == 0 ? nothing : GlobeTileKey(key.tiles, key.level - 1, key.row ÷ 2, key.column ÷ 2)

"""
The tile's corner the texture's coordinates start at, within its parent, and the fraction of the
parent it covers — so the parent's texture can stand in for it until it is loaded.
"""
function globe_tile_in_parent(key::GlobeTileKey)::Tuple{Float32,Float32}
    return (0.5f0 * Float32(key.row % 2), 0.5f0 * Float32(key.column % 2))
end

"""
    globe_tile_level(tiles, pixels_per_radian) -> Int

The coarsest level with at least one texel per screen pixel where the globe is drawn densest (the
middle of its disc), or the finest there is.
"""
function globe_tile_level(tiles::GlobeTileSet, pixels_per_radian::Real)::Int
    for level in 0:(tiles.levels-1)
        texels_per_radian = tiles.tile_size / globe_tile_span(level)
        texels_per_radian >= pixels_per_radian && return level
    end
    return tiles.levels - 1
end
