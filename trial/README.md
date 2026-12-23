# One definition per law: a trial on Gamma and LogNormal

`lean.jl` is the design.
`tails.jl` and `windows.jl` are an earlier version that keeps about 11 digits.
`node.jl` and `batch.jl` hold the gradient rules, which both versions share.

## The design

A family writes one function of plain numbers.
It returns the smaller tail at a point and the tail of the size-biased law, which gives the integral.

```julia
setup(::Type{LogNormal}, μ, σ) = (exp(μ + σ^2 / 2),)
function tails(::Type{LogNormal}, side, t, (μ, σ), c)
    z = (log(t) - μ) / σ
    upper = side === nothing ? z > 0 : side
    s = upper ? invsqrt2 : -invsqrt2
    F = erfc(s * z) / 2
    c === nothing && return upper, F, F
    return upper, F, erfc(s * (z - σ)) / 2
end

setup(::Type{Gamma}, k, θ) = (k * θ, loggamma(k + 1))
function tails(::Type{Gamma}, side, t, (k, θ), c)
    y = t / θ
    upper = side === nothing ? y > k : side
    if c === nothing
        F = gamma_tail(upper, promote(y, k)...)
        return upper, F, F
    end
    term = exp(k * log(y) - y - c[2])
    upper || (G = gamma_tail(false, promote(y, k + 1)...); return upper, G + term, G)
    F = gamma_tail(true, promote(y, k)...)
    return upper, F, F + term
end
```

With `F` and `G` the two tails, `m` the mean and `[l, h]` the window, one line serves every family and both sides:

```julia
v = (h * F_h - l * F_l - m * (G_h - G_l)) / (h - l)
```

Shared code turns `v` into `cdf`, `ccdf`, `logcdf` or `logccdf`.
A call, or a whole batch of points, is one node for every gradient backend, differentiated forwards inside.
A compiled ReverseDiff tape therefore works it out again on each replay, branches included.

## The model

1,000 records, each with its own delay, a one-day window, daily intervals and a truncation time.
Microseconds, through CensoredDistributions, with only the window functions replaced.
"By hand" is the likelihood written out for this one model.
The values agree to 13 digits.

| | Value | ForwardDiff | ReverseDiff replay | Mooncake | Enzyme forward | Enzyme reverse |
|---|---|---|---|---|---|---|
| LogNormal, today | 1031 | 1373 | 54275 | 4040 | 1101 | 2427 |
| LogNormal, design | 649 | 894 | 1621 | 1682 | 756 | 1238 |
| LogNormal, by hand | 336 | 510 | 3505 | 1269 | 498 | 1082 |
| Gamma, today | 1306 | 5388 | 35455 | 7866 | 6529 | 8283 |
| Gamma, design | 1180 | 3661 | 3322 | 3134 | 2578 | 2936 |

For the window functions alone, on 1,000 LogNormals:

| | Value | ForwardDiff | ReverseDiff replay | Mooncake | Enzyme forward | Enzyme reverse |
|---|---|---|---|---|---|---|
| Today | 185 | 211 | 5237 | 678 | 285 | 628 |
| Design | 123 | 163 | 363 | 254 | 181 | 246 |
| By hand | 113 | 184 | 1277 | 253 | 123 | 199 |

So most of what is left between the design and the hand-written model is outside the window functions.

A batch of 30 days of a Gamma `logccdf` goes from 14 to 2.7 µs for the value, and its gradients are 7 to 100 times faster.

**Slower than today**, all for one call at a time:

- the value of a Gamma `cdf`: by about 10% for the tail and 5 to 10% in a window;
- the gradient of a LogNormal `cdf` or `ccdf` tail on Enzyme forward: 33 to 55 ns, as Enzyme can skip the value when only a gradient is asked for;
- the gradient of a LogNormal `logccdf` tail: 45 to 80 ns on ForwardDiff, and up to about twice on Enzyme forward;
- the first Enzyme reverse gradient of a LogNormal window: 13 to 28 s, where a Gamma falls from 48 to 34 s. This was measured on the earlier version, and none of the trial is precompiled.

Every window gradient, and every batch, is faster or level on every backend.

## Which special cases can go

Errors are against 2,200-bit arithmetic, for 12 delays common in models and 12 extreme ones.
Windows run from a minute to a week, at 0.5 to 80 days, with probabilities down to 1e-12.
The design's worst errors on the common delays are 1e-9 in a value and 4e-5 in a gradient.

| Special case today | Protects | Error without it, common delays | Code lines |
|---|---|---|---|
| Series, asymptotic form and switch for the Gamma shape derivative | gradients in the shape | gradient 4e-5, using one extra incomplete gamma | 154 |
| Separate survival formula, and the log read from it near one | upper tail | none: the smaller tail gives both | 106 |
| Series and log forms for a Gamma's lower tail | lower tail, underflow | value 1e-11 | 49 |
| Mean times a tail, in logs | a mean that overflows | none; 3% for a LogNormal with σ = 40 | 14 |
| Choice between two partial means | heavy tails | none; value 3e-5 and gradient 8e-4 for σ = 6 and a one-minute window | 12 |
| Short rule for narrow windows | windows far narrower than the delay | value 1e-9 for a one-minute window | 7 |

**Three cases stay**, at one to four lines each:

- **The smaller tail.** Without it a gradient is 6% out on a common Gamma, and 27 of 432 log survivals are infinite.
- **The first term of a tail that underflows.** Without it 36 of 432 log values on the extreme delays are infinite.
- **A limit on the mean.** Without it a LogNormal with σ = 40 gives `NaN`.

The two families' windows and tails come to 105 code lines, against about 470 today.
The gradient rules are another 356, and should replace most of the per-law rules in the EpiAwareADTools extensions. I have not counted that.

**Likely to go, not yet measured in a window:**

- The derivative code for Beta, T and Skellam laws (261 lines). A plain difference in the shape agrees with it to 4e-7 on the smaller tail, in 0.4 to 1 times the time. Skellam is untested.
- The separate Pareto and InverseGamma windows (95 lines).
- The series in the tilted window, and the small-argument series of the Exponential.
- In CensoredDistributions, the log mass of an interval that underflows.

## Wrong gradients with Distributions alone

For `Gamma`, `Chisq` and `Chi`, Enzyme drops the shape's derivative with no error, in both modes.
It does so for `logcdf`, `logccdf`, `censored` at its limit and the `cdf` of a `truncated` law. The `logpdf` of a `truncated` law is wrong too.
`cdf` and `ccdf` give an error instead.
None of the 15 other laws tested gives a wrong answer; ForwardDiff gives errors for many.

Loading EpiAwareADTools fixes all of these, through its Enzyme rule for `gamma_inc`.
That rule has to survive any move.
The design gives the right answer at a censoring limit on all seven backends.

`truncated` and `censored` laws also fit: their window is the inner law's window between clamped ends.
In the earlier version this matched the CensoredDistributions reference values on every backend. It is not yet in `lean.jl`.

## Tracing for a GPU

The LogNormal formula also works with `ifelse` and no branches (`branchless.jl`), to 4e-16.
It costs 4.3 µs for 30 windows, against 6.3 for one call each and 3.7 for a batch, but leaves out the last two cases that stay.
A Gamma cannot be traced, as Reactant has no incomplete gamma.

## Where EpiAwareADTools could go

Users are packages whose `src` or `ext` calls the function.

| Function | Users | Home |
|---|---|---|
| `cdf_ad_safe` and the three other tails, `pdf_ad_safe`, `logpdf_ad_safe` | Censored, Composed, Convolved, Modified, Reparameterised, ReproductionNumber, ScoringRules | ConvolvedDistributions |
| `quantile_ad_safe` | Modified | ConvolvedDistributions |
| `truncated_ad_safe` | Composed; tests in three others | ConvolvedDistributions |
| Rules for `gamma_inc`, `gamma` and `xlog1py` on Enzyme | everything that loads the package | ConvolvedDistributions |
| `primal`, `primal_distribution`, `safe_partype` | Convolved, Modified, Composed, DistributionsInference, Lowered, Reparameterised, ReproductionNumber, ScoringRules, Recurrences (extension) | ConvolvedDistributions |
| `nondifferentiable` | TimeSeries, ReproductionNumber, Composed, Modified | ComposableRecurrences |
| `matrix_exp` and its three variants | Lowered, ReproductionNumber (`matrix_exp`) | LoweredDistributions |
| `psd_sqrt` | TimeSeries | ComposableTimeSeries |
| `dynamicppl_runtime_activity` | DistributionsInference tests | DistributionsInference |
| `map_params`, `forward_differentiated`, `Constant` | itself only | not needed by the design |
| `logsumexp_stream`, `fixed_draw`, `ad_eltype`, `has_own_method`, `track_rrule` | nobody | delete |

It can be retired, with four things to settle:

- LoweredDistributions uses `primal` but has ConvolvedDistributions only as an extension.
- ReproductionNumber would need LoweredDistributions for `matrix_exp`.
- Composed and Modified have ComposableRecurrences only as an extension, so `nondifferentiable` needs a second home or a dependency.
- ReparameterisedDistributions would hook in through an extension.

## Choices for seabbs

1. Take the design to the other laws, at 1e-6 in values and 1e-4 in gradients?
2. ForwardDiff becomes a dependency of ConvolvedDistributions. Is that fine?
3. Should `tails` be public, so that a user can add a family?
