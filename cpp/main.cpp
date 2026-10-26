#include <algorithm>
#include <fstream>
#include <iostream>
#include <string>
#include <stdexcept>
#include <utility>
#include <random>
#include "dijkstra.h"
#include "relaxation.h"

using namespace std;
unsigned int seed = 42;

Graph loadGraph(const string& filename) {
    ifstream file(filename);

    if (!file)
        throw runtime_error("Cannot open graph file");

    vector<pair<int, int>> edges;
    int u, v;
    int maxNode = -1;

    while (file >> u >> v) {
        if (u < 0 || v < 0)
            throw runtime_error("Negative vertex ID");

        edges.push_back({u, v});
        maxNode = max(maxNode, max(u, v));
    }

    if (edges.empty())
        throw runtime_error("Empty graph");

    int n = maxNode + 1;
    Graph graph(n);

    for (auto [a, b] : edges) { // Add edges to the graph
        graph[a].push_back(b);
        graph[b].push_back(a);
    }

    return graph;
}

vector<int> reconstructPath(
    const ShortestPathResult& result,
    int target
) {
    if (target < 0 || target >= static_cast<int>(result.dist.size()))
        throw invalid_argument("Invalid target");

    vector<int> path;

    if (result.dist[target] == INF)
        return path;

    for (int v = target; v != -1; v = result.parent[v])
        path.push_back(v);

    reverse(path.begin(), path.end());

    return path;
}

int main() {
    Graph graph = loadGraph("../graphs/local_connections_edge_list.txt");

    int n = graph.size();

    std::mt19937 gen(seed);

    //Define the range [1, 10] (inclusive)
    std::uniform_int_distribution<int> dist(1, 10);

    vector<int> weight(n, 1);
    for (int& w : weight) {
        w = dist(gen);
    }

    int source = 0;
    int target = 0;

    std::cout << "Enter source: ";
    std::cin >> source;

    std::cout << "Enter target: ";
    std::cin >> target;

    ShortestPathResult result = dijkstra(graph, weight, source);

    vector<int> path = reconstructPath(result, target);

    cout << "Vertices: " << n << '\n';
    cout << "Distance: " << result.dist[target] << '\n';

    cout << "Path: ";
    for (int v : path)
        cout << v << " ";

    cout << '\n';

    std::vector<long long> dijkstraDistances = result.dist;
    std::vector<long long> relaxationDistances = parallelRelaxation(graph, weight, source);

    for (int v = 0; v < n; v++) {
        if (dijkstraDistances[v] != relaxationDistances[v]) {
            cerr << "Mismatch at vertex " << v << '\n';
            return 1;
        }
    }

    cout << "Dijkstra and relaxation produce the same results.\n";

    return 0;
}
