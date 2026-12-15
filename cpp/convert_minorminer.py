from pathlib import Path

folder = Path("graphs")

lines = (folder / "v3-varied-cost-query.txt").read_text().splitlines()

#Extract seeds
seeds = list(map(int, lines[0].split(":")[1].split()))

#Find where the result section starts
split = lines.index("q distance predecessor")

MAX_DEGREE = 11

#Extract vertex information
weights = []
eligibility = []
adjacency = []
degrees = []
padded_adjacency = []

for line in lines[2:split]:
    q, cost, can_enter, *neighbors = map(int, line.split())

    weights.append(cost)
    eligibility.append(can_enter)
    adjacency.append(neighbors)

#Assign FIFO IDs to costs
costs = sorted({
    weights[v] for v in range(len(weights))
    if v not in seeds and eligibility[v]
})

assert len(costs) <= 3, "Too many cost classes"

cost_to_id = {cost: i + 1 for i, cost in enumerate(costs)}

weight_ids = [
    cost_to_id[weights[v]]
    if v not in seeds and eligibility[v] else 0
    for v in range(len(weights))
]

#Extract expected distances
distances = []

for line in lines[split + 1:]:
    q, distance, *_ = line.split()

    if distance == "unreachable":
        distances.append(0x7FFFFFFFFFFFFFFF)
    else:
        distances.append(int(distance))

#Extract degrees and adjacency lists
for neighbors in adjacency:
    degrees.append(len(neighbors))

    padded_adjacency.extend(neighbors)
    padded_adjacency.extend([0] * (MAX_DEGREE - len(neighbors)))

#Write hexadecimal memory files
def write_mem(filename, values):
    with open(folder / filename, "w") as f:
        for value in values:
            f.write(f"{value:x}\n")

write_mem("trace_seeds.mem", seeds)
write_mem("trace_weights.mem", weights)
write_mem("trace_weight_ids.mem", weight_ids)
write_mem("trace_eligibility.mem", eligibility)
write_mem("trace_expected.mem", distances)
write_mem("trace_adjacency.mem", padded_adjacency)
write_mem("trace_degree.mem", degrees)