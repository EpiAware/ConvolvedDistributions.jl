# The first calls that would otherwise take over half a second to compile. No
# AD package gets a workload. Left out of coverage: precompile time only.
# COV_EXCL_START
@setup_workload begin
    delay, onset = Gamma(2.0, 1.0), LogNormal(1.0, 0.5)
    window = Uniform(0.0, 1.0)
    @compile_workload begin
        pair = convolved(delay, onset)
        logcdf(pair, 3.0)
        logpdf(pair, 3.0)
        logcdf(difference(delay, onset), 1.0)
        logcdf(convolved(window, delay, onset), 3.0)
        logpdf(convolved(onset, onset, onset), 8.0)
    end
end
# COV_EXCL_STOP
