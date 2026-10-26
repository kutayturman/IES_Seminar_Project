#include "dijkstra.h"

#include <functional>
#include <queue>
#include <stdexcept>
#include <utility>
#include <vector>

using namespace std;

using State = pair<long long, int>;

ShortestPathResult dijkstra(
    const Graph& graph,
    const vector<int>& weight,
    int source
) {
    int n = graph.size();

    if (source < 0 || source >= n || weight.size() != graph.size())
        throw invalid_argument("Invalid source or weights");

    for (int w : weight)
        if (w < 0)
            throw invalid_argument("Dijkstra requires nonnegative weights");

    vector<long long> dist(n, INF);
    vector<int> parent(n, -1);

    priority_queue<State, vector<State>, greater<State>> pq;

    dist[source] = 0;
    pq.push({0, source});

    while (!pq.empty()) {
        auto [d, current] = pq.top();
        pq.pop();

        if (d != dist[current])
            continue;

        for (int neighbor : graph[current]) {
            long long newDist = d + weight[neighbor];

            if (newDist < dist[neighbor]) {
                dist[neighbor] = newDist;
                parent[neighbor] = current;
                pq.push({newDist, neighbor});
            }
        }
    }

    return {dist, parent};
}