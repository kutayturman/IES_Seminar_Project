#pragma once

#include <limits>
#include <vector>

using Graph = std::vector<std::vector<int>>;

constexpr long long INF = std::numeric_limits<long long>::max() / 4;

struct ShortestPathResult {
    std::vector<long long> dist;
    std::vector<int> parent;
};

ShortestPathResult dijkstra(
    const Graph& graph,
    const std::vector<int>& weight,
    int source
);