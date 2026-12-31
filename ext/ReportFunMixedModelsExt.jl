module ReportFunMixedModelsExt

using MixedModels
using ReportFun
using ReportFun: OrderedDict, ReportStore, ReportTable
using StatsAPI

function _opt_fit(f, m)::Union{Float64,Nothing}
    try
        v = Float64(f(m))
        return isfinite(v) ? v : nothing
    catch e
        e isa Union{MethodError,ArgumentError} && return nothing
        rethrow()
    end
end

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
        aic = _opt_fit(aic, m),
        bic = _opt_fit(bic, m),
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
            include_fit = false, warn_singular = true, table = false, table_kwargs = (;)) -> m

Record fixed effects (`b`, `SE`, `z`, `p`, and Wald CI from `confint(m)`). Pass `term` (name,
`Symbol`, or index) to record a single coefficient under `key`; omit `term` to record all fixed
effects under `"\$key.<term>"`. Logistic/log-link GLMMs also expose `.or`/`.irr`/`.rr` sub-keys.
Set `include_fit = true` (when `term === nothing`) to also record `n_obs`, `aic`, `bic`, `loglik`,
`deviance`, and grouping-factor counts `n_groups.<factor>`. When `warn_singular = true` (default),
logs a warning if `MixedModels.issingular(m)` is `true`.
"""
function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    m::MixedModels.MixedModel;
    term = nothing,
    include_fit::Bool = false,
    warn_singular::Bool = true,
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
    kwargs...,
)
    if warn_singular && MixedModels.issingular(m)
        @warn "ReportFun: MixedModel recorded under '$key' has a singular fit (issingular == true)"
    end
    terms = _term_entries(m, ReportFun.style_config(store.style).ci_level)
    ReportFun._record_model_terms!(store, key, terms; term = term, kwargs...)
    if include_fit && isnothing(term)
        pre = isempty(key) ? "" : key * "."
        report!(store, pre * "n_obs", Int(nobs(m)))
        for (nm, fn, dig) in (("aic", aic, 1), ("bic", bic, 1), ("loglik", loglikelihood, 2), ("deviance", deviance, 2))
            v = _opt_fit(fn, m)
            isnothing(v) || report!(store, pre * nm, v; digits = dig)
        end
        seen_grp = Set{String}()
        for rt in m.reterms
            g = ReportFun._slugify(string(MixedModels.fname(rt)))
            g in seen_grp && continue
            push!(seen_grp, g)
            report!(store, pre * "n_groups." * g, Int(MixedModels.nlevs(rt)))
        end
    end
    if table !== false
        tname = table === true ? (isempty(key) ? "model" : String(key)) : String(table)
        tbl = ReportTable(tname, m; style = store.style, table_kwargs...)
        ReportFun._put_table!(store, tbl)
    end
    return m
end

# ── LikelihoodRatioTest ─────────────────────────────────────────────────────────────────

function _lrt_model_names(lrt::MixedModels.LikelihoodRatioTest{N}, model_names) where {N}
    if isnothing(model_names)
        return String["Model $i" for i in 1:N]
    elseif model_names === :formulas
        return String[String(f) for f in lrt.formulas]
    else
        length(model_names) == N ||
            throw(ArgumentError("`model_names` length ($(length(model_names))) must match number of models ($N)"))
        return String[String(s) for s in model_names]
    end
end

ReportFun.ReportTable(lrt::MixedModels.LikelihoodRatioTest; kwargs...) = ReportTable("", lrt; kwargs...)

function ReportFun.ReportTable(
    name::AbstractString,
    lrt::MixedModels.LikelihoodRatioTest{N};
    model_names = nothing,
    kwargs...,
) where {N}
    return ReportFun._build_lrt_table(name, lrt, _lrt_model_names(lrt, model_names); kwargs...)
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    lrt::MixedModels.LikelihoodRatioTest{N};
    comparison::Union{Integer,Nothing} = nothing,
    names::Union{AbstractVector{<:AbstractString},Nothing} = nothing,
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
) where {N}
    return ReportFun._record_lrt!(
        store, key, lrt;
        n_models = N, comparison = comparison, names = names,
        table = table, table_kwargs = table_kwargs, default_table_name = "lrt",
    )
end

# ── VarCorr (Random-Effects Variance Components) ────────────────────────────────────────

ReportFun.ReportTable(vc::MixedModels.VarCorr; kwargs...) = ReportTable("", vc; kwargs...)

function ReportFun.ReportTable(
    name::AbstractString,
    vc::MixedModels.VarCorr;
    digits::Integer = 2,
    group_map::Union{AbstractDict,Nothing} = nothing,
    term_map::Union{AbstractDict,Nothing} = nothing,
    caption = "",
    label::AbstractString = "",
    note = "",
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    kwargs...,
)
    max_corr = 0
    for (_, v) in pairs(vc.σρ)
        if !isempty(v.ρ) && any(r -> !(r === -0.0), v.ρ)
            max_corr = max(max_corr, length(v.σ) - 1)
        end
    end

    hdrs = Any["Group", "Term", "Variance", :SD]
    al = Symbol[:l, :l, :r, :r]
    spanners = Pair[]
    if max_corr == 1
        push!(hdrs, "Corr."); push!(al, :r)
    elseif max_corr > 1
        for l in 1:max_corr
            push!(hdrs, string(l)); push!(al, :r)
        end
        push!(spanners, "Corr." => 5:(4 + max_corr))
    end

    rows = Any[]
    dig = Int(digits)
    for (grp_sym, v) in pairs(vc.σρ)
        g_raw = string(grp_sym)
        g_lbl = (!isnothing(group_map) && haskey(group_map, g_raw)) ? group_map[g_raw] : g_raw
        ρ = v.ρ
        ρind = 0
        for (j, (t_sym, σ_val)) in enumerate(pairs(v.σ))
            t_raw = string(t_sym)
            t_lbl = (!isnothing(term_map) && haskey(term_map, t_raw)) ? term_map[t_raw] : t_raw
            sv = Float64(σ_val)
            row = Any[
                j == 1 ? g_lbl : "",
                t_lbl,
                ReportFun._num_cell(abs2(sv); digits = dig),
                ReportFun._num_cell(sv; digits = dig),
            ]
            if max_corr > 0
                corr_cells = Any["" for _ in 1:max_corr]
                for l in 1:(j - 1)
                    ρind += 1
                    ρval = ρ[ρind]
                    if !(ρval === -0.0) && l <= max_corr
                        corr_cells[l] = ReportFun._num_cell(Float64(ρval); digits = 2, bounded = true)
                    end
                end
                append!(row, corr_cells)
            end
            push!(rows, row)
        end
    end
    if !isnothing(vc.s)
        sv = Float64(vc.s)
        res_row = Any[
            "Residual",
            "",
            ReportFun._num_cell(abs2(sv); digits = dig),
            ReportFun._num_cell(sv; digits = dig),
        ]
        max_corr > 0 && append!(res_row, fill("", max_corr))
        push!(rows, res_row)
    end

    return ReportTable(
        name, hdrs, rows;
        spanners = isempty(spanners) ? nothing : spanners,
        align = isnothing(align) ? al : align,
        caption = caption, label = label, note = note,
        kwargs...,
    )
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    vc::MixedModels.VarCorr;
    digits::Union{Integer,Nothing} = nothing,
    unit::AbstractString = "",
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
)
    cfg = ReportFun.style_config(store.style)
    dig = isnothing(digits) ? cfg.stat_digits : Int(digits)
    pre = isempty(key) ? "" : key * "."
    for (grp_sym, v) in pairs(vc.σρ)
        g = ReportFun._slugify(string(grp_sym))
        t_names = [ReportFun._slugify(string(ts)) for ts in keys(v.σ)]
        for (t_slug, σ_val) in zip(t_names, values(v.σ))
            ReportFun._record_stat!(store, pre * g * "." * t_slug; stat = :SD, value = Float64(σ_val), digits = dig, unit = unit)
        end
        ρ = v.ρ
        ρind = 0
        for j in 1:length(t_names)
            for l in 1:(j - 1)
                ρind += 1
                ρval = ρ[ρind]
                ρval === -0.0 && continue
                ckey = pre * g * ".corr_" * t_names[l] * "_" * t_names[j]
                ReportFun._record_stat!(store, ckey; stat = :r, value = Float64(ρval), digits = cfg.stat_digits)
            end
        end
    end
    if !isnothing(vc.s)
        ReportFun._record_stat!(store, pre * "residual"; stat = :SD, value = Float64(vc.s), digits = dig, unit = unit)
    end
    if table !== false
        tname = table === true ? (isempty(key) ? "varcorr" : String(key)) : String(table)
        tbl = ReportTable(tname, vc; digits = dig, table_kwargs...)
        ReportFun._put_table!(store, tbl)
    end
    return vc
end

end # module ReportFunMixedModelsExt
