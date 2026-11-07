# ==============================================================================
#  AdaptiveStealthMAS
#  Turn-based BDI multi-agent stealth simulation (1 intruder vs guards).
#  Julia standard library only. Submodules are included in dependency order;
#  dependencies point only towards modules included earlier.
# ==============================================================================
module AdaptiveStealthMAS

include("Map.jl")
include("Environment.jl")
include("Perception.jl")
include("Pathfinding.jl")
include("BDI.jl")
include("Communication.jl")
include("Agents.jl")
include("Simulation.jl")
include("Experiments.jl")

end # module AdaptiveStealthMAS
