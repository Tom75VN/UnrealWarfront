Warfront = Warfront or {}

-- Public keys of the Worker's membership ticket signatures (decision 0061),
-- by key id. Public on purpose: they only verify. Written by the companion
-- repository's worker/scripts/ticket-key.mjs, at most two at a time (rotation).
-- Empty: no ticket can be verified yet, every player stays unverified, nobody
-- is blocked (OBSERVE mode), and scoreboards shared in the channel are not
-- accepted. unrealWarfront gets the key of its own Worker once it exists: the
-- Forever Worker's key was removed so its tickets and boards never count here.
Warfront.TicketKeys = {
  schema = 1,
  keys = {
    ["1"] = "b23608aad4846cfe34189b709944d4977f193e4a4b5772df140b73f091fc4d3b",
  },
}
