# [Developer documentation](@id developer)

This section is the developer documentation for ConvolvedDistributions.jl.
It contains guides and resources for contributors and maintainers.

## Contributing to ConvolvedDistributions.jl

These pages cover contributing:

- **[Contributing guide](@ref developer-contributing)**: How to contribute code, documentation, and issues, plus the Taskfile workflow and quality gates
- **[Adding a new combination](@ref extending)**: The `AbstractConvolvedDistribution` contract and the conventions `Convolved`, `Difference`, and `Product` follow, as a template for a new family member
- **[Release process](@ref developer-release-process)**: How releases and versioning work in this repository

For general Julia development setup, see the [EpiAware site](https://epiaware.org/).

For common development questions, including how to run tests faster while iterating, see the [Developer FAQ](@ref developer-faq).

This repository adopts shared configuration and test infrastructure from [EpiAwarePackageTools](https://github.com/EpiAware/EpiAwarePackageTools.jl).
The kit repository documents which files are managed and how they stay current.

---

*For users looking to get started with the package, see the [Getting started](@ref getting-started) section.*
