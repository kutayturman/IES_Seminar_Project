from pathlib import Path

N = 1440
MAX_DEGREE = 11

adj = [[] for _ in range(N)]

for line in (Path("./graphs") / "local_connections_edge_list.txt").read_text().splitlines():
    u, v = map(int, line.split())
    adj[u].append(v)
    adj[v].append(u)

assert sum(map(len, adj)) == 15232
assert max(map(len, adj)) <= MAX_DEGREE

with open(Path("./graphs") / "adjacency1440.mem", "w") as a, \
     open(Path("./graphs") / "degree1440.mem", "w") as d:
    for neighbors in adj:
        d.write(f"{len(neighbors):X}\n")
        for v in neighbors + [0] * (MAX_DEGREE - len(neighbors)):
            a.write(f"{v:03X}\n")