
#include <vector>
#include <limits>
#include <stdexcept>
#include <iostream>
#include "relaxation.h"

using namespace std;

vector<long long> parallelRelaxation(
    const vector<vector<int>>& graph,
    const vector<int>& weight,
    int source
) {
    const int n = graph.size();
    const long long INF = numeric_limits<long long>::max() / 4;

    if (weight.size() != graph.size() || source < 0 || source >= n)
        throw invalid_argument("Invalid graph, weights, or source");

    vector<long long> dist(n, INF);
    dist[source] = 0;

    // Total statistics
    int rounds = 0;
    long long totalAttempts = 0;
    long long totalSuccessful = 0;
    bool stabilized = (n == 1);

    for (int iteration = 0; iteration < n - 1; iteration++) {
        rounds++;

        vector<long long> next = dist;
        bool changed = false;

        // Statistics for THIS round
        long long attempts = 0;
        long long successful = 0;
        int improvedVertices = 0;

        for (int u = 0; u < n; u++) {
            if (dist[u] == INF)
                continue;

            for (int v : graph[u]) {

                // 1. Every edge examination
                attempts++;

                long long candidate = dist[u] + weight[v];

                if (candidate < next[v]) {

                    // 3. Count each vertex only once
                    if (next[v] == dist[v])
                        improvedVertices++;

                    // 2. Count successful relaxation
                    successful++;

                    next[v] = candidate;
                    changed = true;
                }
            }
        }

        totalAttempts += attempts;
        totalSuccessful += successful;

        cout << "Round " << rounds
             << " | Attempts: " << attempts
             << " | Successful: " << successful
             << " | Improved vertices: " << improvedVertices
             << '\n';

        dist.swap(next);

        if (!changed) {
            stabilized = true;
            break;
        }
    }

    const char* reason = stabilized
        ? "All distances stabilized"
        : "Maximum rounds reached";

    cout << "\nRelaxation finished after " << rounds
         << " rounds. Reason: " << reason << '\n';

    cout << "Total attempts: " << totalAttempts << '\n';
    cout << "Total successful: " << totalSuccessful << '\n';

    return dist;
}
