module ReportFunGLMExt

using GLM
using ReportFun
using ReportFun: OrderedDict, ReportStore, ReportTable
using StatsAPI
using StatsModels

const _GLMModel = Union{
    GLM.LinearModel,
    GLM.GeneralizedLinearModel,
    StatsModels.TableRegressionModel{<:GLM.LinearModel},
    StatsModels.TableRegressionModel{<:GLM.GeneralizedLinearModel},
}

_unwrap(m::StatsModels.TableRegressionModel) = m.model
_unwrap(m) = m
_is_linear(m::_GLMModel) = _unwrap(m) isa GLM.LinearModel
_is_logit(m::_GLMModel) = _unwrap(m) isa GLM.GeneralizedLinearModel && nameof(typeof(GLM.Link(_unwrap(m).rr))) === :LogitLink

function _term_entries(m::_GLMModel, level::Real)
    ct = coeftable(m; level = level)
    ci = confint(m; level = level)
    lin, logit = _is_linear(m), _is_logit(m)
    skind = lin ? "t" : (lowercase(strip(String(ct.colnms[ct.teststatcol]))) == "t" ? "t" : "z")
    out = Pair{String,OrderedDict{String,Any}}[]
    for (i, nm) in enumerate(String.(ct.rownms))
        b = Float64(ct.cols[1][i])
        lo, hi = Float64(ci[i, 1]), Float64(ci[i, 2])
        raw = OrderedDict{String,Any}(
            "b" => b,
            "se" => Float64(ct.cols[2][i]),
            "stat" => Float64(ct.cols[ct.teststatcol][i]),
            "stat_kind" => skind,
            "p" => Float64(ct.cols[ct.pvalcol][i]),
            "ci_low" => lo,
            "ci_high" => hi,
            "n_obs" => Int(nobs(m)),
        )
        skind == "t" && (raw["df"] = Float64(dof_residual(m)))
        if logit  # display transformation of the reported log-odds estimate and CI
            raw["or"] = exp(b)
            raw["or_ci_low"] = exp(lo)
            raw["or_ci_high"] = exp(hi)
        end
        push!(out, nm => raw)
    end
    return out
end

function ReportFun._model_table_spec(m::_GLMModel, level::Real)
    terms = _term_entries(m, level)
    lin, logit = _is_linear(m), _is_logit(m)
    skind = isempty(terms) ? (lin ? :t : :z) : Symbol(terms[1].second["stat_kind"])
    return (
        terms = terms,
        is_linear = lin,
        is_logit = logit,
        stat_kind = skind,
        df = skind === :t ? Float64(dof_residual(m)) : nothing,
        n_obs = Int(nobs(m)),
        r2 = lin ? Float64(r2(m)) : nothing,
        adj_r2 = lin ? Float64(adjr2(m)) : nothing,
        aic = try Float64(aic(m)) catch; nothing end,
        bic = try Float64(bic(m)) catch; nothing end,
        is_singular = false,
    )
end

ReportFun.ReportTable(m::_GLMModel; kwargs...) = ReportTable("", m; kwargs...)

function ReportFun.ReportTable(
    name::AbstractString,
    m::_GLMModel;
    style::ReportFun.AbstractReportStyle = APA7(),
    kwargs...,
)
    spec = ReportFun._model_table_spec(m, ReportFun.style_config(style).ci_level)
    return ReportFun._build_regression_table(name, spec; style = style, kwargs...)
end

"""
    report!(store, key, m::Union{LinearModel, GeneralizedLinearModel}; term = nothing,
            include_intercept = false, coef_map = nothing, show_or = false, unit = "",
            signed = false, digits = nothing, table = false, table_kwargs = (;)) -> m

Record coefficients (`b`, `SE`, `t(df)` or `z`, `p`, CI from `confint`). Pass `term` (name,
`Symbol`, or index) to record a single coefficient under `key`; omit `term` to record all
coefficients under `"\$key.<term>"` (plus `"\$key.r2"` and `"\$key.adj_r2"` for linear models).
Logistic models also expose `.or`, `.or_ci`, `.or_str`. Pass `table = true` (or a table name)
to also record a formatted regression [`ReportTable`](@ref).
"""
function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    m::_GLMModel;
    term = nothing,
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
    kwargs...,
)
    cfg = ReportFun.style_config(store.style)
    terms = _term_entries(m, cfg.ci_level)
    ReportFun._record_model_terms!(store, key, terms; term = term, kwargs...)
    if isnothing(term) && _is_linear(m)
        pre = isempty(key) ? "" : key * "."
        report!(store, pre * "r2"; stat = :R2, value = r2(m), digits = cfg.eta_digits)
        report!(store, pre * "adj_r2"; stat = :R2_adj, value = adjr2(m), digits = cfg.eta_digits)
    end
    if table !== false
        tname = table === true ? (isempty(key) ? "model" : String(key)) : String(table)
        tbl = ReportTable(tname, m; style = store.style, table_kwargs...)
        ReportFun._put_table!(store, tbl)
    end
    return m
end

end # module ReportFunGLMExt
