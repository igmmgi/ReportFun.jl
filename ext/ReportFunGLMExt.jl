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

function _exp_ratio_label(m::_GLMModel)::Union{Symbol,Nothing}
    u = _unwrap(m)
    u isa GLM.GeneralizedLinearModel || return nothing
    lnk = nameof(typeof(GLM.Link(u.rr)))
    lnk === :LogitLink && return :OR
    if lnk === :LogLink
        dist = nameof(typeof(u.rr.d))
        (dist === :Poisson || dist === :NegativeBinomial) && return :IRR
        (dist === :Bernoulli || dist === :Binomial) && return :RR
        return :RR
    end
    return nothing
end

function _term_entries(m::_GLMModel, level::Real)
    ct = coeftable(m; level = level)
    ci = confint(m; level = level)
    lin = _is_linear(m)
    exp_lbl = _exp_ratio_label(m)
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
        if !isnothing(exp_lbl)  # display transformation of reported log-scale estimate and CI
            if exp_lbl === :OR
                raw["or"] = exp(b)
                raw["or_ci_low"] = exp(lo)
                raw["or_ci_high"] = exp(hi)
            else
                raw["exp_label"] = string(exp_lbl)
                raw["exp_b"] = exp(b)
                raw["exp_ci_low"] = exp(lo)
                raw["exp_ci_high"] = exp(hi)
            end
        end
        push!(out, nm => raw)
    end
    return out
end

function ReportFun._model_table_spec(m::_GLMModel, level::Real)
    terms = _term_entries(m, level)
    lin = _is_linear(m)
    exp_lbl = _exp_ratio_label(m)
    skind = isempty(terms) ? (lin ? :t : :z) : Symbol(terms[1].second["stat_kind"])
    return (
        terms = terms,
        is_linear = lin,
        is_logit = exp_lbl === :OR,
        exp_label = exp_lbl,
        stat_kind = skind,
        df = skind === :t ? Float64(dof_residual(m)) : nothing,
        n_obs = Int(nobs(m)),
        r2 = lin ? Float64(r2(m)) : nothing,
        adj_r2 = lin ? Float64(adjr2(m)) : nothing,
        aic = try Float64(GLM.aic(m)) catch; nothing end,
        bic = try Float64(GLM.bic(m)) catch; nothing end,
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
            signed = false, digits = nothing, include_fit = false,
            table = false, table_kwargs = (;)) -> m

Record coefficients (`b`, `SE`, `t(df)` or `z`, `p`, CI from `confint`). Pass `term` (name,
`Symbol`, or index) to record a single coefficient under `key`; omit `term` to record all
coefficients under `"\$key.<term>"` (plus `"\$key.r2"` and `"\$key.adj_r2"` for linear models).
Logistic/log-link models also expose `.or`/`.irr`/`.rr` sub-keys. Set `include_fit = true`
(when `term === nothing`) to also record `n_obs`, `aic`, `bic`, `deviance`, `loglik`, and
(for linear models with an intercept and at least one predictor) the omnibus `f_test`.
Pass `table = true` (or a table name) to also record a formatted regression [`ReportTable`](@ref).
"""
function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    m::_GLMModel;
    term = nothing,
    include_fit::Bool = false,
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
    kwargs...,
)
    cfg = ReportFun.style_config(store.style)
    terms = _term_entries(m, cfg.ci_level)
    ReportFun._record_model_terms!(store, key, terms; term = term, kwargs...)
    if isnothing(term)
        pre = isempty(key) ? "" : key * "."
        if _is_linear(m)
            report!(store, pre * "r2"; stat = :R2, value = r2(m), digits = cfg.eta_digits)
            report!(store, pre * "adj_r2"; stat = :R2_adj, value = adjr2(m), digits = cfg.eta_digits)
        end
        if include_fit
            report!(store, pre * "n_obs", Int(nobs(m)))
            try report!(store, pre * "aic", Float64(GLM.aic(m)); digits = 1) catch end
            try report!(store, pre * "bic", Float64(GLM.bic(m)); digits = 1) catch end
            try report!(store, pre * "deviance", Float64(deviance(m)); digits = 2) catch end
            try report!(store, pre * "loglik", Float64(loglikelihood(m)); digits = 2) catch end
            if _is_linear(m)
                u = _unwrap(m)
                if GLM.hasintercept(u) && dof(u) > 2
                    report!(store, pre * "f_test", GLM.ftest(u))
                end
            end
        end
    end
    if table !== false
        tname = table === true ? (isempty(key) ? "model" : String(key)) : String(table)
        tbl = ReportTable(tname, m; style = store.style, table_kwargs...)
        ReportFun._put_table!(store, tbl)
    end
    return m
end

# ── GLM.SingleFTestResult & GLM.FTestResult ─────────────────────────────────────────────

"""
    report!(store, key, ft::GLM.SingleFTestResult; digits = nothing) -> ft

Record an omnibus `GLM.ftest(mod)` against the null model as an `:anova` entry
(`F(df1, df2) = ..., p = ...`, with `n = ft.nobs`).
"""
function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    ft::GLM.SingleFTestResult;
    digits::Union{Integer,Nothing} = nothing,
)
    df1 = Int(ft.dof)
    df2 = Int(ft.nobs) - df1 - 1
    ReportFun._record_anova!(store, key; F = Float64(ft.fstat), df = (df1, df2), p = Float64(ft.pval), n = Int(ft.nobs), digits = digits)
    return ft
end

ReportFun.ReportTable(ft::GLM.FTestResult; kwargs...) = ReportTable("", ft; kwargs...)

"""
    ReportTable([name,] ft::GLM.FTestResult; model_names = nothing, include_stars = false,
                caption = "", label = "", note = :auto, style = APA7(), kwargs...)

Build a nested linear-model comparison table from `GLM.ftest(m1, m2, ...)`.
"""
function ReportFun.ReportTable(
    name::AbstractString,
    ft::GLM.FTestResult{N};
    model_names::Union{AbstractVector{<:AbstractString},Nothing} = nothing,
    include_stars::Union{Bool,Symbol} = false,
    caption = "",
    label::AbstractString = "",
    note = :auto,
    style::ReportFun.AbstractReportStyle = APA7(),
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    kwargs...,
) where {N}
    N >= 2 || throw(ArgumentError("FTestResult requires at least 2 models"))
    stars_mode = ReportFun._check_stars_mode(include_stars)
    mnames = if isnothing(model_names)
        String["Model $i" for i in 1:N]
    else
        length(model_names) == N ||
            throw(ArgumentError("`model_names` length ($(length(model_names))) must match number of models ($N)"))
        String[String(s) for s in model_names]
    end

    hdrs = Any["Model", :df, ("Δ", :df), "SSR", :R2, ("Δ", :R2), :F, :p]
    al = Symbol[:l, :r, :r, :r, :r, :r, :r, :r]
    if stars_mode === :column
        push!(hdrs, ""); push!(al, :l)
    end

    rows = Any[]
    for i in 1:N
        row = Any[
            mnames[i],
            ReportFun._num_cell(ft.dof[i]; is_int = true),
            i == 1 ? nothing : ReportFun._num_cell(ft.dof[i] - ft.dof[i - 1]; is_int = true),
            ReportFun._num_cell(ft.ssr[i]; digits = 2),
            ReportFun._num_cell(ft.r2[i]; digits_kind = "eta", bounded = true),
        ]
        if i == 1
            push!(row, nothing, nothing, nothing)
            stars_mode === :column && push!(row, "")
        else
            pv = Float64(ft.pval[i])
            push!(row, ReportFun._num_cell(ft.r2[i] - ft.r2[i - 1]; digits_kind = "eta", bounded = true))
            push!(row, ReportFun._num_cell(ft.fstat[i]; digits_kind = "stat"))
            push!(row, ReportFun._num_cell(pv; is_p = true, attach_stars = (stars_mode === :attach)))
            stars_mode === :column && push!(row, ReportFun._num_cell(pv; is_stars = true))
        end
        push!(rows, row)
    end

    resolved_note = if note === :auto
        ctx_t = ReportFun.RenderContext(style, :text)
        sentences = Vector{Any}[Any[:N, " = $(ReportFun.fmt_int(ctx_t, ft.nobs))."]]
        stars_mode !== :none && push!(sentences, ReportFun._stars_note_parts(style))
        ReportFun._join_note_sentences(sentences)
    else
        note
    end

    return ReportTable(
        name, hdrs, rows;
        align = isnothing(align) ? al : align,
        caption = caption, label = label, note = resolved_note,
        kwargs...,
    )
end

"""
    report!(store, key, ft::GLM.FTestResult; comparison = nothing, names = nothing,
            table = false, table_kwargs = (;)) -> ft

Record nested linear-model `F`-tests from `GLM.ftest(m1, m2, ...)` as `:anova` entries.
For 2 models (or when `comparison::Int` selects step `i` comparing model `i+1` vs `i`), records
directly under `key`. For 3+ models without `comparison`, records each sequential comparison under
`"\$key.<name>"` (default `m2_vs_m1`, `m3_vs_m2`, …). Pass `table = true` (or a table name) to
also record a model-comparison [`ReportTable`](@ref).
"""
function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    ft::GLM.FTestResult{N};
    comparison::Union{Integer,Nothing} = nothing,
    names::Union{AbstractVector{<:AbstractString},Nothing} = nothing,
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
) where {N}
    N >= 2 || throw(ArgumentError("FTestResult requires at least 2 models"))
    n_cmp = N - 1
    function _rec_step(k::AbstractString, idx::Int)
        df1 = abs(Int(ft.dof[idx + 1]) - Int(ft.dof[idx]))
        df2 = Int(ft.nobs) - max(Int(ft.dof[idx]), Int(ft.dof[idx + 1])) + 1
        ReportFun._record_anova!(store, k; F = Float64(ft.fstat[idx + 1]), df = (df1, df2), p = Float64(ft.pval[idx + 1]), n = Int(ft.nobs))
    end
    if !isnothing(comparison)
        idx = Int(comparison)
        (1 <= idx <= n_cmp) || throw(BoundsError(1:n_cmp, idx))
        _rec_step(key, idx)
    elseif n_cmp == 1
        _rec_step(key, 1)
    else
        step_names = if isnothing(names)
            String["m$(idx + 1)_vs_m$(idx)" for idx in 1:n_cmp]
        else
            length(names) == n_cmp ||
                throw(ArgumentError("`names` length ($(length(names))) must match number of comparisons ($n_cmp)"))
            String[ReportFun._slugify(s) for s in names]
        end
        pre = isempty(key) ? "" : key * "."
        for idx in 1:n_cmp
            _rec_step(pre * step_names[idx], idx)
        end
    end
    if table !== false
        tname = table === true ? (isempty(key) ? "ftest" : String(key)) : String(table)
        tbl = ReportTable(tname, ft; style = store.style, table_kwargs...)
        ReportFun._put_table!(store, tbl)
    end
    return ft
end

# ── StatsModels.LRTestResult (e.g. `StatsModels.lrtest(g1, g2)`) ────────────────────────

ReportFun.ReportTable(lrt::StatsModels.LRTestResult; kwargs...) = ReportTable("", lrt; kwargs...)

"""
    ReportTable([name,] lrt::StatsModels.LRTestResult; model_names = nothing, include_stars = false,
                caption = "", label = "", note = :auto, style = APA7(), kwargs...)

Build a publication likelihood-ratio model-comparison table from `StatsModels.lrtest(m1, m2, ...)`.
"""
function ReportFun.ReportTable(
    name::AbstractString,
    lrt::StatsModels.LRTestResult{N};
    model_names::Union{AbstractVector{<:AbstractString},Nothing} = nothing,
    include_stars::Union{Bool,Symbol} = false,
    caption = "",
    label::AbstractString = "",
    note = :auto,
    style::ReportFun.AbstractReportStyle = APA7(),
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    kwargs...,
) where {N}
    N >= 2 || throw(ArgumentError("LRTestResult requires at least 2 models"))
    stars_mode = ReportFun._check_stars_mode(include_stars)
    mnames = if isnothing(model_names)
        String["Model $i" for i in 1:N]
    else
        length(model_names) == N ||
            throw(ArgumentError("`model_names` length ($(length(model_names))) must match number of models ($N)"))
        String[String(s) for s in model_names]
    end

    hdrs = Any["Model", :df, ("Δ", :df), "LogLik", "Deviance", :chisq, :p]
    al = Symbol[:l, :r, :r, :r, :r, :r, :r]
    if stars_mode === :column
        push!(hdrs, ""); push!(al, :l)
    end

    rows = Any[]
    for i in 1:N
        row = Any[
            mnames[i],
            ReportFun._num_cell(lrt.dof[i]; is_int = true),
            i == 1 ? nothing : ReportFun._num_cell(abs(lrt.dof[i] - lrt.dof[i - 1]); is_int = true),
            ReportFun._num_cell(lrt.loglikelihood[i]; digits = 1),
            ReportFun._num_cell(lrt.deviance[i]; digits = 1),
        ]
        if i == 1
            push!(row, nothing, nothing)
            stars_mode === :column && push!(row, "")
        else
            chi = 2.0 * abs(Float64(lrt.loglikelihood[i]) - Float64(lrt.loglikelihood[i - 1]))
            pv = Float64(lrt.pval[i])
            push!(row, ReportFun._num_cell(chi; digits_kind = "stat"))
            push!(row, ReportFun._num_cell(pv; is_p = true, attach_stars = (stars_mode === :attach)))
            stars_mode === :column && push!(row, ReportFun._num_cell(pv; is_stars = true))
        end
        push!(rows, row)
    end

    resolved_note = if note === :auto
        ctx_t = ReportFun.RenderContext(style, :text)
        sentences = Vector{Any}[Any[:N, " = $(ReportFun.fmt_int(ctx_t, lrt.nobs))."]]
        stars_mode !== :none && push!(sentences, ReportFun._stars_note_parts(style))
        ReportFun._join_note_sentences(sentences)
    else
        note
    end

    return ReportTable(
        name, hdrs, rows;
        align = isnothing(align) ? al : align,
        caption = caption, label = label, note = resolved_note,
        kwargs...,
    )
end

"""
    report!(store, key, lrt::StatsModels.LRTestResult; comparison = nothing, names = nothing,
            table = false, table_kwargs = (;)) -> lrt

Record likelihood-ratio test results from `lrtest(m1, m2, ...)` as `:chisq` entries.
For 2 models (or when `comparison::Int` selects step `i`), records directly under `key`.
For 3+ models without `comparison`, records each comparison under `"\$key.<name>"` (default
`m2_vs_m1`, `m3_vs_m2`, …). Pass `table = true` (or a table name) to also record a
model-comparison [`ReportTable`](@ref).
"""
function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    lrt::StatsModels.LRTestResult{N};
    comparison::Union{Integer,Nothing} = nothing,
    names::Union{AbstractVector{<:AbstractString},Nothing} = nothing,
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
) where {N}
    N >= 2 || throw(ArgumentError("LRTestResult requires at least 2 models"))
    n_cmp = N - 1
    function _rec_step(k::AbstractString, idx::Int)
        chi = 2.0 * abs(Float64(lrt.loglikelihood[idx + 1]) - Float64(lrt.loglikelihood[idx]))
        ddf = abs(Int(lrt.dof[idx + 1]) - Int(lrt.dof[idx]))
        ReportFun._record_chisq!(store, k; chisq = chi, df = ddf, p = Float64(lrt.pval[idx + 1]), n = Int(lrt.nobs))
    end
    if !isnothing(comparison)
        idx = Int(comparison)
        (1 <= idx <= n_cmp) || throw(BoundsError(1:n_cmp, idx))
        _rec_step(key, idx)
    elseif n_cmp == 1
        _rec_step(key, 1)
    else
        step_names = if isnothing(names)
            String["m$(idx + 1)_vs_m$(idx)" for idx in 1:n_cmp]
        else
            length(names) == n_cmp ||
                throw(ArgumentError("`names` length ($(length(names))) must match number of comparisons ($n_cmp)"))
            String[ReportFun._slugify(s) for s in names]
        end
        pre = isempty(key) ? "" : key * "."
        for idx in 1:n_cmp
            _rec_step(pre * step_names[idx], idx)
        end
    end
    if table !== false
        tname = table === true ? (isempty(key) ? "lrtest" : String(key)) : String(table)
        tbl = ReportTable(tname, lrt; style = store.style, table_kwargs...)
        ReportFun._put_table!(store, tbl)
    end
    return lrt
end

end # module ReportFunGLMExt
