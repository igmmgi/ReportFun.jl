module ReportFunMixedModelsExt

using MixedModels
using ReportFun
using ReportFun: OrderedDict, ReportStore, ReportTable
using StatsAPI

function _exp_ratio_label(m::MixedModels.MixedModel)::Union{Symbol,Nothing}
    m isa MixedModels.GeneralizedLinearMixedModel || return nothing
    lnk = nameof(typeof(m.resp.link))
    lnk === :LogitLink && return :OR
    if lnk === :LogLink
        dist = nameof(typeof(m.resp.d))
        (dist === :Poisson || dist === :NegativeBinomial) && return :IRR
        (dist === :Bernoulli || dist === :Binomial) && return :RR
        return :RR
    end
    return nothing
end

function _glmm_confint_consistent(
    m::MixedModels.MixedModel,
    ci_lo::Vector{Float64},
    ci_hi::Vector{Float64},
    level::Real,
)::Bool
    m isa MixedModels.GeneralizedLinearMixedModel || return true
    se_glmm = Float64.(stderror(m))
    se_lmm = Float64.(stderror(m.LMM))
    isapprox(se_glmm, se_lmm; rtol = 1e-6) && return true
    # MixedModels <= v5.14 confint(::MixedModel) uses m.beta ± z * m.stderror (which forwards to
    # m.LMM.stderror), producing dispersion-scaled CI widths that match confint(m.LMM) rather than
    # stderror(m). Detect and skip those CIs so we never report inconsistent intervals.
    lmm_ci = confint(m.LMM; level = level)
    lmm_width = Float64.(collect(lmm_ci.upper)) .- Float64.(collect(lmm_ci.lower))
    ci_width = ci_hi .- ci_lo
    if length(lmm_width) == length(ci_width) && isapprox(ci_width, lmm_width; rtol = 1e-6)
        @warn "MixedModels.confint(m) disagrees with stderror(m) on this GLMM (upstream dispersion bug); omitting .ci/.or_ci. Pass explicit CIs or contrasts if needed." maxlog = 1
        return false
    end
    return true
end

function _term_entries(m::MixedModels.MixedModel, level::Real)
    ct = coeftable(m)
    names = String.(ct.rownms)
    ci_tbl = confint(m; level = level)                           # Wald CIs reported by MixedModels
    ci_names = String.(collect(ci_tbl.coef))
    ci_lo, ci_hi = Float64.(collect(ci_tbl.lower)), Float64.(collect(ci_tbl.upper))
    use_ci = _glmm_confint_consistent(m, ci_lo, ci_hi, level)
    exp_lbl = _exp_ratio_label(m)
    entries = Pair{String,OrderedDict{String,Any}}[]
    for (i, nm) in enumerate(names)
        j = use_ci ? findfirst(==(nm), ci_names) : nothing
        lo, hi = isnothing(j) ? (NaN, NaN) : (ci_lo[j], ci_hi[j])
        b = Float64(ct.cols[1][i])
        raw = OrderedDict{String,Any}(
            "b" => b,
            "se" => Float64(ct.cols[2][i]),
            "stat" => Float64(ct.cols[3][i]),
            "stat_kind" => "z",
            "p" => Float64(ct.cols[ct.pvalcol][i]),
            "n_obs" => Int(nobs(m)),
            "is_singular" => Bool(MixedModels.issingular(m)),
        )
        if use_ci && isfinite(lo) && isfinite(hi)
            raw["ci_low"] = lo
            raw["ci_high"] = hi
        end
        if !isnothing(exp_lbl)  # display transformation of reported log-scale estimate and CI
            if exp_lbl === :OR
                raw["or"] = exp(b)
                if use_ci && isfinite(lo) && isfinite(hi)
                    raw["or_ci_low"] = exp(lo)
                    raw["or_ci_high"] = exp(hi)
                end
            else
                raw["exp_label"] = string(exp_lbl)
                raw["exp_b"] = exp(b)
                if use_ci && isfinite(lo) && isfinite(hi)
                    raw["exp_ci_low"] = exp(lo)
                    raw["exp_ci_high"] = exp(hi)
                end
            end
        end
        push!(entries, nm => raw)
    end
    return entries
end

function ReportFun._model_table_spec(m::MixedModels.MixedModel, level::Real)
    terms = _term_entries(m, level)
    exp_lbl = _exp_ratio_label(m)
    return (
        terms = terms,
        is_linear = false,
        is_logit = exp_lbl === :OR,
        exp_label = exp_lbl,
        stat_kind = :z,
        df = nothing,
        n_obs = Int(nobs(m)),
        r2 = nothing,
        adj_r2 = nothing,
        aic = try Float64(aic(m)) catch; nothing end,
        bic = try Float64(bic(m)) catch; nothing end,
        is_singular = Bool(MixedModels.issingular(m)),
    )
end

ReportFun.ReportTable(m::MixedModels.MixedModel; kwargs...) = ReportTable("", m; kwargs...)

function ReportFun.ReportTable(
    name::AbstractString,
    m::MixedModels.MixedModel;
    style::ReportFun.AbstractReportStyle = APA7(),
    kwargs...,
)
    spec = ReportFun._model_table_spec(m, ReportFun.style_config(style).ci_level)
    return ReportFun._build_regression_table(name, spec; style = style, kwargs...)
end

"""
    report!(store, key, m::MixedModels.MixedModel; term = nothing, include_intercept = false,
            coef_map = nothing, show_or = false, unit = "", signed = false, digits = nothing,
            table = false, table_kwargs = (;)) -> m

Record fixed effects (`b`, `SE`, `z`, `p`, and Wald CI from `confint(m)`). Pass `term` (name,
`Symbol`, or index) to record a single coefficient under `key`; omit `term` to record all fixed
effects under `"\$key.<term>"`. Logistic GLMMs also expose `.or`, `.or_ci`, `.or_str`.
Pass `table = true` (or a table name) to also record a formatted regression [`ReportTable`](@ref).
"""
function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    m::MixedModels.MixedModel;
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
    kwargs...,
)
    terms = _term_entries(m, ReportFun.style_config(store.style).ci_level)
    ReportFun._record_model_terms!(store, key, terms; kwargs...)
    if table !== false
        tname = table === true ? (isempty(key) ? "model" : String(key)) : String(table)
        tbl = ReportTable(tname, m; style = store.style, table_kwargs...)
        ReportFun._put_table!(store, tbl)
    end
    return m
end

end # module ReportFunMixedModelsExt
