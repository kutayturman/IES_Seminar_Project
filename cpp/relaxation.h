#pragma once

#include <limits>
#include <vector>
#include <iostream>

using Graph = std::vector<std::vector<int>>;

std::vector<long long> parallelRelaxation(
    const Graph& graph,
    const std::vector<int>& weight,
    int source
);