module ReportFunHypothesisTestsExt

using HypothesisTests
using ReportFun
using ReportFun: ReportStore
using StatsAPI

function _safe_confint(test, level::Float64)
    try
        lo, hi = confint(test; level = level)
        flo, fhi = Float64(lo), Float64(hi)
        return (isfinite(flo) && isfinite(fhi)) ? (flo, fhi) : nothing
    catch e
        e isa Union{MethodError,ArgumentError,DomainError} && return nothing
        rethrow()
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
    show_ci::Bool = false,
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
)
    diff = test isa HypothesisTests.OneSampleTTest ? test.xbar - test.μ0 : test.xbar
    report!(
        store, key;
        t = test.t, df = test.df, p = pvalue(test; tail = tail),
        diff = diff, se = test.stderr, ci = _safe_confint(test, ReportFun.style_config(store.style).ci_level),
        show_ci = show_ci,
        means = means, m1 = m1, m2 = m2, sds = sds, sd1 = sd1, sd2 = sd2, means_sep = means_sep,
        unit = unit, signed = signed, digits = digits,
    )
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.ZTest;
    tail::Symbol = :both,
    show_ci::Bool = false,
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
)
    diff = test isa HypothesisTests.OneSampleZTest ? test.xbar - test.μ0 : test.xbar
    ci = _safe_confint(test, ReportFun.style_config(store.style).ci_level)
    raw = ReportFun._raw(; z = Float64(test.z), p = Float64(pvalue(test; tail = tail)), diff = Float64(diff), se = Float64(test.stderr))
    ReportFun._ci_raw!(raw, ci)
    meta = ReportFun._meta(; unit = String(unit), signed = signed, digits = digits, show_ci = show_ci ? true : nothing)
    ReportFun._put_entry!(store, key, ReportFun.ReportEntry(:ztest, raw; meta = meta))
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.CorrelationTest;
    tail::Symbol = :both,
    show_ci::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
)
    report!(
        store, key;
        r = test.r, p = pvalue(test; tail = tail), n = test.n, df = dof(test),
        ci = _safe_confint(test, ReportFun.style_config(store.style).ci_level),
        show_ci = show_ci, partial = test.k > 0, digits = digits,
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

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.BinomialTest;
    tail::Symbol = :both,
    digits::Integer = 1,
)
    report!(store, key; count = test.x, total = test.n, p = pvalue(test; tail = tail), digits = digits)
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.FisherExactTest;
    tail::Symbol = :both,
    digits::Union{Integer,Nothing} = nothing,
)
    cfg = ReportFun.style_config(store.style)
    dig = isnothing(digits) ? cfg.es_digits : Int(digits)
    ci = _safe_confint(test, cfg.ci_level)
    report!(store, key; OR = Float64(test.ω), ci = ci, p = pvalue(test; tail = tail), digits = dig)
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.VarianceEqualityTest;
    tail::Symbol = :right,
    digits::Union{Integer,Nothing} = nothing,
)
    df = dof(test)
    stat = Float64(HypothesisTests.teststatistic(test))
    p = Float64(pvalue(test; tail = tail))
    n = sum(Int, nobs(test))
    if df isa Tuple
        ReportFun._record_anova!(store, key; F = stat, df = df, p = p, n = n, digits = digits)
    else
        ReportFun._record_chisq!(store, key; chisq = stat, df = df, p = p, n = n)
    end
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.VarianceFTest;
    tail::Symbol = :both,
    digits::Union{Integer,Nothing} = nothing,
)
    ReportFun._record_anova!(
        store, key;
        F = Float64(test.F), df = (test.df_x, test.df_y), p = Float64(pvalue(test; tail = tail)),
        n = Int(test.n_x) + Int(test.n_y), digits = digits,
    )
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.BartlettTest;
    tail::Symbol = :right,
)
    ReportFun._record_chisq!(
        store, key;
        chisq = Float64(test.L′), df = dof(test), p = Float64(pvalue(test; tail = tail)),
        n = sum(Int, nobs(test)),
    )
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.ShapiroWilkTest;
    digits::Union{Integer,Nothing} = nothing,
)
    dig = isnothing(digits) ? ReportFun.style_config(store.style).stat_digits : Int(digits)
    ReportFun._record_stat!(store, key; stat = :W_sw, value = Float64(test.W), p = Float64(pvalue(test)), digits = dig)
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.KSTest;
    tail::Symbol = :both,
    digits::Union{Integer,Nothing} = nothing,
)
    dig = isnothing(digits) ? ReportFun.style_config(store.style).stat_digits : Int(digits)
    ReportFun._record_stat!(store, key; stat = :D, value = Float64(test.δ), p = Float64(pvalue(test; tail = tail)), digits = dig)
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.SignTest;
    tail::Symbol = :both,
    digits::Integer = 1,
)
    report!(store, key; count = test.x, total = test.n, p = pvalue(test; tail = tail), digits = digits)
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.JarqueBeraTest;
    digits::Union{Integer,Nothing} = nothing,
)
    dig = isnothing(digits) ? ReportFun.style_config(store.style).stat_digits : Int(digits)
    ReportFun._record_stat!(store, key; stat = :JB, value = Float64(test.JB), df = 2, p = Float64(pvalue(test)), digits = dig)
    return test
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    test::HypothesisTests.OneSampleADTest;
    digits::Union{Integer,Nothing} = nothing,
)
    dig = isnothing(digits) ? ReportFun.style_config(store.style).stat_digits : Int(digits)
    ReportFun._record_stat!(store, key; stat = :A2, value = Float64(test.A²), p = Float64(pvalue(test)), digits = dig)
    return test
end

end # module ReportFunHypothesisTestsExt
