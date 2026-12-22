# PACKAGE-OWNED — scaffold writes this once and never overwrites it.
#
# Package-specific configuration read by the managed `make.jl`. It drives the
# Literate.jl tutorial pipeline and the README/index link rewrites, and lists
# the linkcheck URLs to ignore. The defaults below build a site with no
# tutorials, so a fresh package needs no edits here; fill these in as the docs
# grow. CensoredDistributions.jl's `docs/make.jl` is a worked example of the
# values these consts take.

# The generated API pages name types by their qualified path, such as
# `Distributions.Discrete`, and Documenter evaluates those names in `Main`.
using Distributions: Distributions

# Tutorial source `.jl` files (Literate scripts) under `TUTORIALS_SUBDIR`.
#
# Light tutorials emit `@example` blocks that Documenter runs in-process; keep
# cheap tutorials here.
const LIGHT_TUTORIALS = String[]

# Heavy tutorials (live MCMC fits, multi-backend AD, plotting) are each
# executed once in a fresh subprocess so native/memory state cannot
# accumulate. The AD-backends tutorial was retired: its content now lives
# on the AD-comparison benchmark page (`HEAVY_BENCHMARKS` below), which
# carries the `ad-backends` anchor so existing `@ref` links keep resolving.
const HEAVY_TUTORIALS = [
    "convolving-distributions.jl",
    "difference-distributions.jl",
    "product-distributions.jl",
    "ratio-distributions.jl",
    "compound-distributions.jl",
]

# Where the tutorial `.jl` sources and rendered `.md` pages live, relative to
# `docs/src`.
const TUTORIALS_SUBDIR = "tutorials"

# Fast-build stubs (`--skip-notebooks`): `"file.md" => "# Heading"` pairs. The
# heading should preserve the tutorial's `@id` (e.g.
# `"# [Title](@id my-anchor)"`) so cross-references from other pages still
# resolve in a fast build.
const TUTORIAL_STUBS = [
    "convolving-distributions.md" => "# [Convolving distributions](@id convolving-distributions)",
    "difference-distributions.md" => "# [The difference of two delays](@id difference-distributions)",
    "product-distributions.md" => "# [The product of two delays](@id product-distributions)",
    "ratio-distributions.md" => "# [The ratio of two delays](@id ratio-distributions)",
    "compound-distributions.md" => "# [Compound distributions](@id compound-distributions)",
]

# Heavy tutorials that always render from their `TUTORIAL_STUBS` heading and
# never execute, independent of `--skip-notebooks` — the escape hatch for a
# heavy tutorial with a problem of its own (e.g. a model that does not
# terminate in reasonable time), so it need not block its siblings from
# running for real. Leave empty; every heavy tutorial with no such problem
# should execute.
const FORCE_STUB_TUTORIALS = String[]

# The `docs/src/benchmarks/` Literate pipeline: its own heavy list and
# stubs, mirroring `HEAVY_TUTORIALS`/`TUTORIAL_STUBS` above but rooted at
# `docs/src/benchmarks`, so the AD-comparison report gets its own
# top-level "Benchmarks" nav group. The page itself is kit-managed; only
# this registration is package-owned.
const HEAVY_BENCHMARKS = ["ad-comparison.jl"]

# Fast-build stubs for `HEAVY_BENCHMARKS`, same convention as
# `TUTORIAL_STUBS`. Carries both the page's own `ad-comparison` anchor
# and the retired tutorial's `ad-backends` anchor, so an existing `@ref
# ad-backends` link still resolves.
const BENCHMARK_STUBS = [
    "ad-comparison.md" => "# [AD backend comparison](@id ad-comparison)\n\n## [Choosing a backend](@id ad-backends)",
]

# Where the AD-comparison page reads the gradient numbers published by the
# benchmark run, relative to `docs/`. With the default `nothing` the page reads
# the `benchmarks` branch and, where that holds no gradient numbers, measures
# every (backend, scenario) pair itself in the docs process. That is the whole
# AD grid in one process: it exhausts the memory of a CI runner and the build
# dies. Naming a location here means the page never measures live: a build with
# no results renders a note that the numbers are not available. Nothing is
# written to this location yet; once the benchmark workflow has published
# gradient numbers from `main`, set this back to `nothing` to read them from
# the `benchmarks` branch.
const AD_BENCHMARK_RESULTS = "ad-benchmark-results"

# The benchmark tier whose published results the page reads; `nothing` reads
# the tier every push times.
const AD_BENCHMARK_TIER = nothing

# Regexes for URLs to skip during the (full-build) linkcheck, e.g. a page
# published by a separate workflow that is not yet live.
# - The stable docs URL 404s until the first tagged release deploys; drop
#   the ignore after that.
const LINKCHECK_IGNORE = [
    r"convolveddistributions\.epiaware\.org/stable",
]

# README -> index.md link rewrites: `from => to` pairs applied line by line,
# e.g. rewriting an absolute docs URL to an in-site `@ref` so links stay within
# the built version.
const INDEX_REWRITES = Pair{String, String}[]

# Whether README ```julia blocks become runnable `@example readme` blocks on the
# generated home page. Keep `true` when the README's examples are real, runnable
# code; set `false` when they are illustrative (placeholder names) and must not
# execute.
const README_EXECUTE = true

# README headings whose whole section (heading + body, up to the next heading
# of the same or a higher level) is dropped when generating the home page. The
# managed badge block is always stripped via its `<!-- badges:start/end -->`
# markers; this list is the package-owned hook for omitting any OTHER named
# section from the home page (the managed build hardcodes none). Leave empty to
# keep the whole README — content tables and all.
const INDEX_STRIP_SECTIONS = String[]

# Whether the build generates the benchmark page
# (`src/benchmarks/over-time.md`): the package-owned `docs/benchmarks.md`
# prose hook plus the rendered performance history (the timeline
# published to the repo's `benchmarks` branch). Defaults to the
# `benchmarks` flag the package was scaffolded with; `false` drops the
# page and `make.jl` also omits its `pages.jl` nav entry.
const BENCHMARK_PAGE = true

# --- docs/pages.jl: the documentation skeleton ------------------------------
const TUTORIALS = [
    "Convolving distributions" => "convolving-distributions.md",
    "The difference of two delays" => "difference-distributions.md",
    "The product of two delays" => "product-distributions.md",
    "The ratio of two delays" => "ratio-distributions.md",
    "Compound distributions" => "compound-distributions.md",
]

const HOW_TO_GUIDES = [
    "Installation" => "installation.md",
    "FAQ" => "faq.md",
]

const DEVELOPMENT_EXTEND_PAGE = "Adding a new combination" => "developer/extending.md"
