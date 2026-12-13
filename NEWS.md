GitHub releases (auto-generated from merged PRs) cover releases.
This page records breaking changes ahead of the release that carries them.

## 0.5.0

### Breaking changes

- `convolve_series` and `delay_masses` are removed, with no deprecation or replacement in this package.
  Timeseries convolution over discrete delay kernels now lives in `ComposableRecurrences.Convolution`.
  Discretise continuous delays onto a lag grid with `CensoredDistributions.interval_censored` or `double_interval_censored` and pass the masses to `Convolution`.
- Packages that call `convolve_series` (for example `ComposedDistributions` before its move to `ComposableRecurrences`) must not allow `ConvolvedDistributions` 0.5.
  Cap their `[compat]` at `"0.4"` until they migrate.
