# Assumes its being run from the Fugl project root: `julia docs/make_local.jl`.

using Pkg
Pkg.activate("docs/")
# Fugl is a path dependency, so its own dependencies change under the docs manifest; resolve picks
# that up (instantiate alone only warns).
Pkg.resolve()
Pkg.instantiate()

ENV["LOCAL"] = "true"

include("make.jl")
