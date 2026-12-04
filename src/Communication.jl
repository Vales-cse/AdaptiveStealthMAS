# ==============================================================================
#  Communication
#  Messages between guards, delivered by a Network one turn later (like `Red` in
#  the reference example, with latency 1 and no losses). Every message is an
#  `inform`: it tells something, it does not order. The intruder is not on the network.
#
#  Depends on: Map
# ==============================================================================
module Communication

using ..Map

export Message, MESSAGE_TYPES, Network, send!, deliverable!, addressed_to

const MESSAGE_TYPES = (:intruder_detected, :sensor_alert)

struct Message
    sender::Int
    receiver::Union{Int,Symbol}   # a guard id, or :all (every other guard)
    type::Symbol                  # one of MESSAGE_TYPES
    pos::Pos                      # where the intruder was seen / the alarm cell
    t::Int                        # turn sent = turn it was perceived
end

mutable struct Network
    queue::Vector{Tuple{Int,Message}}   # (delivery turn, message)
    log::Vector{Message}                # everything sent (the metric counts this)
end
Network() = Network(Tuple{Int,Message}[], Message[])

# Sent at t, delivered at t+1.
function send!(net::Network, m::Message)
    m.type in MESSAGE_TYPES || throw(ArgumentError("unknown message type :$(m.type)"))
    push!(net.queue, (m.t + 1, m))
    push!(net.log, m)
    m
end

# Take the messages due at turn t, in sending order (agents send in id order).
function deliverable!(net::Network, t::Int)
    due = [m for (when, m) in net.queue if when <= t]
    filter!(x -> first(x) > t, net.queue)
    due
end

# What `id` receives: :all reaches every guard except the sender, never the intruder.
addressed_to(msgs::Vector{Message}, id::Int) =
    [m for m in msgs if id != INTRUDER_ID && m.sender != id && (m.receiver == :all || m.receiver == id)]

end # module Communication
