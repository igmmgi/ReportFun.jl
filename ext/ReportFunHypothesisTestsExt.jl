module ReportFunHypothesisTestsExt

using HypothesisTests
using ReportFun
using ReportFun: ReportStore
using StatsAPI

function _safe_confint(test, level::Float64)
    try
        lo, hi = confint(test; level = level)
        return (Float64(lo), Float64(hi))
    catch
        return nothing
    end
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::Union{HypothesisTests.OneSampleTTest,HypothesisTests.EqualVarianceTTest,HypothesisTests.UnequalVarianceTTest};
    tail::Symbol = :both,
    means::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    m1::Union{Real,Nothing} = nothing,
    m2::Union{Real,Nothing} = nothing,
    sds::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    sd1::Union{Real,Nothing} = nothing,
    sd2::Union{Real,Nothing} = nothing,
    means_sep::AbstractString = " vs. ",
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
)
    diff = test isa HypothesisTests.OneSampleTTest ? test.xbar - test.μ0 : test.xbar
    report!(
        store, key;
        t = test.t, df = test.df, p = pvalue(test; tail = tail),
        diff = diff, se = test.stderr, ci = _safe_confint(test, ReportFun.style_config(store.style).ci_level),
        means = means, m1 = m1, m2 = m2, sds = sds, sd1 = sd1, sd2 = sd2, means_sep = means_sep,
        unit = unit, signed = signed, digits = digits,
    )
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.CorrelationTest;
    tail::Symbol = :both,
    digits::Union{Integer,Nothing} = nothing,
)
    report!(
        store, key;
        r = test.r, p = pvalue(test; tail = tail), n = test.n, df = dof(test),
        ci = _safe_confint(test, ReportFun.style_config(store.style).ci_level), partial = test.k > 0, digits = digits,
    )
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::Union{HypothesisTests.ExactMannWhitneyUTest,HypothesisTests.ApproximateMannWhitneyUTest};
    tail::Symbol = :both,
)
    report!(store, key; U = test.U, p = pvalue(test; tail = tail))
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::Union{HypothesisTests.ExactSignedRankTest,HypothesisTests.ApproximateSignedRankTest};
    tail::Symbol = :both,
)
    report!(store, key; W = test.W, p = pvalue(test; tail = tail))
    return test
end

function ReportFun.report!(store::ReportStore, key::AbstractString, test::HypothesisTests.KruskalWallisTest)
    report!(store, key; H = test.H, df = test.df, p = pvalue(test))
    return test
end

function ReportFun.report!(store::ReportStore, key::AbstractString, test::HypothesisTests.PowerDivergenceTest)
    report!(store, key; chisq = test.stat, df = test.df, p = pvalue(test), n = test.n)
    return test
end

function ReportFun.report!(store::ReportStore, key::AbstractString, test::HypothesisTests.BinomialTest; digits::Integer = 1)
    report!(store, key; count = test.x, total = test.n, p = pvalue(test), digits = digits)
    return test
end

end # module ReportFunHypothesisTestsExt
