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
            include_fit = false, warn_singular = true, table = false, table_kwargs = (;)) -> m

Record fixed effects (`b`, `SE`, `z`, `p`, and Wald CI from `confint(m)`). Pass `term` (name,
`Symbol`, or index) to record a single coefficient under `key`; omit `term` to record all fixed
effects under `"\$key.<term>"`. Logistic/log-link GLMMs also expose `.or`/`.irr`/`.rr` sub-keys.
Set `include_fit = true` (when `term === nothing`) to also record `n_obs`, `aic`, `bic`, `loglik`,
`deviance`, and grouping-factor counts `n_groups.<factor>`. When `warn_singular = true` (default),
a warning is logged if `MixedModels.issingular(m)` is `true`.
Pass `table = true` (or a table name) to also record a formatted regression [`ReportTable`](@ref).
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
        try report!(store, pre * "aic", Float64(aic(m)); digits = 1) catch end
        try report!(store, pre * "bic", Float64(bic(m)); digits = 1) catch end
        try report!(store, pre * "loglik", Float64(loglikelihood(m)); digits = 2) catch end
        try report!(store, pre * "deviance", Float64(deviance(m)); digits = 2) catch end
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

"""
    ReportTable([name,] lrt::MixedModels.LikelihoodRatioTest; model_names = nothing,
                include_stars = false, caption = "", label = "", note = :auto, style = APA7(), kwargs...)

Build a publication model-comparison table from `MixedModels.likelihoodratiotest(m1, m2, ...)`.
Pass `model_names = ["Null", "Full"]` or `model_names = :formulas`.
"""
function ReportFun.ReportTable(
    name::AbstractString,
    lrt::MixedModels.LikelihoodRatioTest{N};
    model_names = nothing,
    include_stars::Union{Bool,Symbol} = false,
    caption = "",
    label::AbstractString = "",
    note = :auto,
    style::ReportFun.AbstractReportStyle = APA7(),
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    kwargs...,
) where {N}
    N >= 2 || throw(ArgumentError("LikelihoodRatioTest requires at least 2 models"))
    stars_mode = ReportFun._check_stars_mode(include_stars)
    mnames = _lrt_model_names(lrt, model_names)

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
    report!(store, key, lrt::MixedModels.LikelihoodRatioTest; comparison = nothing,
            names = nothing, table = false, table_kwargs = (;)) -> lrt

Record likelihood-ratio test results as `:chisq` entries (`χ²(Δdf, N = ...)`, `p`).
For 2 models (or when `comparison::Int` selects step `i` comparing model `i+1` vs `i`), records
directly under `key`. For 3+ models without `comparison`, records each sequential comparison under
`"\$key.<name>"` (default `m2_vs_m1`, `m3_vs_m2`, …). Pass `table = true` (or a table name) to
also record a model-comparison [`ReportTable`](@ref).
"""
function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    lrt::MixedModels.LikelihoodRatioTest{N};
    comparison::Union{Integer,Nothing} = nothing,
    names::Union{AbstractVector{<:AbstractString},Nothing} = nothing,
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
) where {N}
    N >= 2 || throw(ArgumentError("LikelihoodRatioTest requires at least 2 models"))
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
        tname = table === true ? (isempty(key) ? "lrt" : String(key)) : String(table)
        tbl = ReportTable(tname, lrt; style = store.style, table_kwargs...)
        ReportFun._put_table!(store, tbl)
    end
    return lrt
end

# ── VarCorr (Random-Effects Variance Components) ────────────────────────────────────────

ReportFun.ReportTable(vc::MixedModels.VarCorr; kwargs...) = ReportTable("", vc; kwargs...)

"""
    ReportTable([name,] vc::MixedModels.VarCorr; digits = 2, group_map = nothing,
                term_map = nothing, caption = "", label = "", note = "", kwargs...)

Build a publication variance-components table (`Group | Term | Variance | SD [| Corr.]`) from
`MixedModels.VarCorr(m)`.
"""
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

"""
    report!(store, key, vc::MixedModels.VarCorr; digits = nothing, unit = "",
            table = false, table_kwargs = (;)) -> vc

Record random-effects standard deviations (`SD`) under `"\$key.<group>.<term>"` (plus
`"\$key.<group>.corr_<t1>_<t2>"` for non-zero random-effects correlations and `"\$key.residual"`
when a residual SD is present). Pass `table = true` (or a table name) to also record a
variance-components [`ReportTable`](@ref).
"""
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
