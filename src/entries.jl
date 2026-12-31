"""
    ReportEntry(kind::Symbol, raw::AbstractDict; meta = Dict(), source = nothing)

A recorded statistical result: `kind` selects the [`render_kind`](@ref) method, `raw` holds the
full-precision values (`Float64`, `Int`, `String`, `Bool`), and `meta` holds display options
(units, digits, sign, …). `source` tags the analysis script that recorded the entry.
"""
struct ReportEntry
    kind::Symbol
    raw::OrderedDict{String,Any}
    meta::OrderedDict{String,Any}
    source::Union{String,Nothing}
end

function ReportEntry(
    kind::Symbol,
    raw::AbstractDict;
    meta::AbstractDict = OrderedDict{String,Any}(),
    source::Union{AbstractString,Nothing} = nothing,
)
    r = OrderedDict{String,Any}(string(k) => v for (k, v) in raw)
    m = OrderedDict{String,Any}(string(k) => v for (k, v) in meta)
    return ReportEntry(kind, r, m, isnothing(source) ? nothing : String(source))
end

_with_source(e::ReportEntry, src::Union{String,Nothing}) = ReportEntry(e.kind, e.raw, e.meta, src)

# ── Raw-value accessors ─────────────────────────────────────────────────────────────────

_opt(d::AbstractDict, k::AbstractString) = (haskey(d, k) && !isnothing(d[k])) ? d[k] : nothing

"Optional finite Float64 (`nothing` when absent, `nothing`, NaN, or Inf)."
function _optf(d::AbstractDict, k::AbstractString)
    v = _opt(d, k)
    v isa Real || return nothing
    f = Float64(v)
    return isfinite(f) ? f : nothing
end

"Required Float64 (NaN when absent, rendered as `NA`)."
_reqf(d::AbstractDict, k::AbstractString) = (v = _opt(d, k); v isa Real ? Float64(v) : NaN)

_meta_int(e::ReportEntry, k::AbstractString, default::Integer) = Int(something(_opt(e.meta, k), default))
_meta_bool(e::ReportEntry, k::AbstractString, default::Bool = false) = Bool(something(_opt(e.meta, k), default))
_meta_str(e::ReportEntry, k::AbstractString, default::AbstractString = "") = string(something(_opt(e.meta, k), default))

# ── Extensible rendering ────────────────────────────────────────────────────────────────

"""
    render_kind(::Val{kind}, entry::ReportEntry, ctx::RenderContext) -> OrderedDict{String,String}

Render an entry of a given `kind`. Must return a dictionary whose `""` key is the full inline
string and whose other keys are the automatic sub-keys (`"p"`, `"p_str"`, `"es"`, …).

Add a method to support a new statistic without modifying ReportFun:

```julia
function ReportFun.render_kind(::Val{:auc}, e::ReportEntry, ctx::RenderContext)
    v = ReportFun.fmt_num(ctx, e.raw["auc"]; digits = 2, bounded = true)
    return OrderedDict("" => ReportFun.sym_eq(ctx, :AUC, v), "auc" => v)
end
report!("clf.auc", ReportEntry(:auc, Dict("auc" => 0.873)))
```
"""
function render_kind(::Val{K}, ::ReportEntry, ::RenderContext) where {K}
    throw(ArgumentError(
        "No renderer for entry kind :$K. Define `ReportFun.render_kind(::Val{:$K}, entry::ReportEntry, ctx::RenderContext)`.",
    ))
end

"""
    render_entry_map(entry::ReportEntry, style::AbstractReportStyle = APA7(); target::Symbol = :text)

Render `entry` to an `OrderedDict` mapping `""` (the full inline string) and every automatic
sub-key to formatted strings for `target`.
"""
function render_entry_map(
    entry::ReportEntry,
    style::AbstractReportStyle = APA7();
    target::Symbol = :text,
)::OrderedDict{String,String}
    ctx = RenderContext(style, target)
    out = render_kind(Val(entry.kind), entry, ctx)
    haskey(out, "") || throw(ArgumentError("render_kind for :$(entry.kind) must return a \"\" (root) key"))
    return OrderedDict{String,String}(String(k) => String(v) for (k, v) in out)
end

function _set_p!(out, ctx::RenderContext, p; label::Symbol = :p)
    pp = fmt_p(ctx, p; label = label)
    out["p"] = pp.cell
    out["p_val"] = pp.val
    out["p_rel"] = pp.rel
    out["p_str"] = pp.clause
    out["stars"] = fmt_stars(ctx, p; superscript = false)
    return pp
end

function _fmt_val_unit(ctx::RenderContext, val_s::AbstractString, unit::AbstractString)::String
    isempty(unit) && return cell(ctx, val_s)
    if is_math_target(ctx)
        if unit == "%" && cell(ctx, val_s) == val_s
            return val_s * unit_text(ctx, unit)
        end
        return math_wrap(ctx, val_s * unit_math(ctx, unit))
    end
    return val_s * unit_text(ctx, unit)
end

# ── ANOVA ───────────────────────────────────────────────────────────────────────────────

function _select_anova_es(raw, cfg::CustomStyle)
    pref = cfg.anova_effect_size
    pref === :none && return (nothing, NaN)
    for sym in (pref === :auto ? (:etap2, :etag2, :eta2, :omega2) : (pref,))
        v = _optf(raw, string(sym))
        isnothing(v) || return (sym, v)
    end
    return (nothing, NaN)
end

function render_kind(::Val{:anova}, e::ReportEntry, ctx::RenderContext)
    raw, cfg = e.raw, ctx.cfg
    out = OrderedDict{String,String}()
    d_dig = _meta_int(e, "digits", cfg.stat_digits)
    is_jk = _meta_bool(e, "jackknife")
    f_sym = is_jk ? :Fc : :F

    df1, df2 = fmt_df(ctx, _reqf(raw, "dfn")), fmt_df(ctx, _reqf(raw, "dfd"))
    F_s = fmt_num(ctx, _reqf(raw, "F"); digits = d_dig)
    stat_str = sym_eq(ctx, f_sym, F_s; lhs = sym_with_df(ctx, f_sym, (df1, df2)))
    out["df1"], out["df2"], out["df"] = df1, df2, "$(df1), $(df2)"
    out["F"] = cell(ctx, F_s)
    is_jk && (out["Fc"] = out["F"])
    out["stat_str"] = stat_str
    pp = _set_p!(out, ctx, _reqf(raw, "p"))
    parts = String[stat_str, pp.clause]

    n_v = _opt(raw, "n_id")
    isnothing(n_v) || (out["n"] = fmt_int(ctx, n_v))
    mse_v = _optf(raw, "mse")
    if !isnothing(mse_v)
        mse_s = fmt_num(ctx, mse_v; digits = d_dig)
        out["mse"] = cell(ctx, mse_s)
        out["mse_str"] = sym_eq(ctx, :MSE, mse_s)
    end
    ssn_v = _optf(raw, "ssn")
    isnothing(ssn_v) || (out["ssn"] = cell(ctx, fmt_num(ctx, ssn_v; digits = d_dig)))
    ssd_v = _optf(raw, "ssd")
    isnothing(ssd_v) || (out["ssd"] = cell(ctx, fmt_num(ctx, ssd_v; digits = d_dig)))

    es_sym, es_val = _select_anova_es(raw, cfg)
    if !isnothing(es_sym)
        es_s = fmt_num(ctx, es_val; digits = cfg.eta_digits, bounded = true)
        out["es"] = out[string(es_sym)] = cell(ctx, es_s)
        out["es_str"] = sym_eq(ctx, es_sym, es_s)
        push!(parts, out["es_str"])
        elo, ehi = _optf(raw, "es_ci_low"), _optf(raw, "es_ci_high")
        if !isnothing(elo) && !isnothing(ehi)
            es_lvl = Float64(something(_opt(e.meta, "es_ci_level"), cfg.ci_level))
            out["es_ci"] = fmt_ci(ctx, elo, ehi; digits = cfg.eta_digits, bounded = true, prefix = false, level = es_lvl)
            out["es_ci_str"] = fmt_ci(ctx, elo, ehi; digits = cfg.eta_digits, bounded = true, level = es_lvl)
            push!(parts, out["es_ci_str"])
        end
    end

    eps_v = _optf(raw, "epsilon")
    if !isnothing(eps_v)
        eps_type = Symbol(_meta_str(e, "epsilon_type", "generic"))
        eps_sym = eps_type === :GG ? :eps_gg : (eps_type === :HF ? :eps_hf : :eps)
        show_eps = Symbol(_meta_str(e, "show_eps", "auto"))
        eps_s = fmt_num(ctx, eps_v; digits = cfg.stat_digits, bounded = true)
        out["eps"] = cell(ctx, eps_s)
        eps_type === :GG && (out["eps_gg"] = out["eps"])
        eps_type === :HF && (out["eps_hf"] = out["eps"])
        out["eps_str"] = sym_eq(ctx, eps_sym, eps_s)
        if show_eps === :always || (show_eps === :auto && eps_v < 1.0 - 1e-9)
            push!(parts, out["eps_str"])
        end
    end

    mw = _optf(raw, "mauchly_w")
    mp_v = _optf(raw, "mauchly_p")
    if !isnothing(mw)
        w_s = fmt_num(ctx, mw; digits = cfg.stat_digits, bounded = true)
        out["mauchly_w"] = cell(ctx, w_s)
        w_eq = sym_eq(ctx, :W_mauchly, w_s)
        if !isnothing(mp_v)
            mp = fmt_p(ctx, mp_v)
            out["mauchly_p"] = mp.cell
            out["mauchly_p_str"] = mp.clause
            out["mauchly_str"] = "$(w_eq), $(mp.clause)"
        else
            out["mauchly_str"] = w_eq
        end
    end

    out[""] = join(parts, ", ")
    return out
end

# ── Mauchly's test of sphericity ────────────────────────────────────────────────────────

function render_kind(::Val{:mauchly}, e::ReportEntry, ctx::RenderContext)
    raw, cfg = e.raw, ctx.cfg
    out = OrderedDict{String,String}()
    w_s = fmt_num(ctx, _reqf(raw, "W"); digits = _meta_int(e, "digits", cfg.stat_digits), bounded = true)
    stat_str = sym_eq(ctx, :W_mauchly, w_s)
    out["W"] = cell(ctx, w_s)
    out["stat_str"] = stat_str
    pp = _set_p!(out, ctx, _reqf(raw, "p"))
    out[""] = "$(stat_str), $(pp.clause)"
    return out
end

# ── Bayes factors (shared) ──────────────────────────────────────────────────────────────

function _bf_pair(raw)
    b01, b10 = _optf(raw, "bf01"), _optf(raw, "bf10")
    isnothing(b01) && isnothing(b10) && return nothing
    isnothing(b01) && return (bf01 = 1.0 / b10, bf10 = b10)
    isnothing(b10) && return (bf01 = b01, bf10 = 1.0 / b01)
    return (bf01 = b01, bf10 = b10)
end

function _set_bf!(out, ctx::RenderContext, bfs, digits::Integer)
    b01 = fmt_bf(ctx, bfs.bf01; digits = digits, label = :bf01)
    b10 = fmt_bf(ctx, bfs.bf10; digits = digits, label = :bf10)
    out["bf01"], out["bf10"] = b01.cell, b10.cell
    out["bf01_str"] = b01.clause
    out["bf10_str"] = b10.clause
    return out
end

# ── t-tests ─────────────────────────────────────────────────────────────────────────────

function render_kind(::Val{:ttest}, e::ReportEntry, ctx::RenderContext)
    raw, cfg = e.raw, ctx.cfg
    out = OrderedDict{String,String}()
    unit = _meta_str(e, "unit")
    signed = _meta_bool(e, "signed")
    d_dig = _meta_int(e, "digits", cfg.desc_digits)

    df_s = fmt_df(ctx, _reqf(raw, "df"))
    t_s = fmt_num(ctx, _reqf(raw, "t"); digits = cfg.stat_digits)
    stat_str = sym_eq(ctx, :t, t_s; lhs = sym_with_df(ctx, :t, df_s))
    out["df"], out["t"], out["stat_str"] = df_s, cell(ctx, t_s), stat_str
    pp = _set_p!(out, ctx, _reqf(raw, "p"))
    parts = String[stat_str, pp.clause]

    for es_sym in (:dz, :d, :g)
        v = _optf(raw, string(es_sym))
        isnothing(v) && continue
        ev = cfg.signed_effect_size ? v : abs(v)
        es_s = fmt_num(ctx, ev; digits = cfg.es_digits)
        out["es"] = out[string(es_sym)] = cell(ctx, es_s)
        out["es_str"] = sym_eq(ctx, es_sym, es_s)
        push!(parts, out["es_str"])
        elo, ehi = _optf(raw, "es_ci_low"), _optf(raw, "es_ci_high")
        if !isnothing(elo) && !isnothing(ehi)
            es_lvl = Float64(something(_opt(e.meta, "es_ci_level"), cfg.ci_level))
            out["es_ci"] = fmt_ci(ctx, elo, ehi; digits = cfg.es_digits, prefix = false, level = es_lvl)
            out["es_ci_str"] = fmt_ci(ctx, elo, ehi; digits = cfg.es_digits, level = es_lvl)
            push!(parts, out["es_ci_str"])
        end
        break
    end

    dv = _optf(raw, "diff")
    if !isnothing(dv)
        d_s = fmt_num(ctx, dv; digits = d_dig, signed = signed)
        out["diff"] = is_math_target(ctx) ? math_wrap(ctx, d_s * unit_math(ctx, unit)) : d_s * unit_text(ctx, unit)
    end
    se = _optf(raw, "se")
    isnothing(se) || (out["se"] = cell(ctx, fmt_num(ctx, se; digits = d_dig)))
    lo, hi = _optf(raw, "ci_low"), _optf(raw, "ci_high")
    if !isnothing(lo) && !isnothing(hi)
        out["ci"] = fmt_ci(ctx, lo, hi; digits = d_dig, signed = signed, unit = unit, prefix = false)
        out["ci_str"] = fmt_ci(ctx, lo, hi; digits = d_dig, signed = signed, unit = unit)
        _meta_bool(e, "show_ci") && push!(parts, out["ci_str"])
    end

    for (mk, sdk) in (("m1", "sd1"), ("m2", "sd2"))
        mv = _optf(raw, mk)
        if !isnothing(mv)
            ms = fmt_num(ctx, mv; digits = d_dig, signed = signed)
            out[mk] = _fmt_val_unit(ctx, ms, unit)
            out["$(mk)_num"] = cell(ctx, ms)
            out["$(mk)_str"] = sym_eq(ctx, :M, ms; unit = unit)
        end
        sv = _optf(raw, sdk)
        if !isnothing(sv)
            ss = fmt_num(ctx, sv; digits = d_dig)
            out[sdk] = cell(ctx, ss)
            out["$(sdk)_str"] = sym_eq(ctx, :SD, ss; unit = unit)
            haskey(out, "$(mk)_str") && (out["$(mk)_$(sdk)_str"] = "$(out["$(mk)_str"]), $(out["$(sdk)_str"])")
        end
    end
    if haskey(out, "m1_num") && haskey(out, "m2")
        sep = _meta_str(e, "means_sep", " vs. ")
        out["means_str"] = "$(out["m1_num"])$(sep)$(out["m2"])"
    end

    bfs = _bf_pair(raw)
    if !isnothing(bfs)
        _set_bf!(out, ctx, bfs, cfg.es_digits)
        if _meta_bool(e, "show_bf")
            push!(parts, _meta_str(e, "orientation", "bf01") == "bf10" ? out["bf10_str"] : out["bf01_str"])
        end
    end

    out[""] = join(parts, ", ")
    return out
end

# ── z-tests ─────────────────────────────────────────────────────────────────────────────

function render_kind(::Val{:ztest}, e::ReportEntry, ctx::RenderContext)
    raw, cfg = e.raw, ctx.cfg
    out = OrderedDict{String,String}()
    unit = _meta_str(e, "unit")
    signed = _meta_bool(e, "signed")
    d_dig = _meta_int(e, "digits", cfg.desc_digits)

    z_s = fmt_num(ctx, _reqf(raw, "z"); digits = cfg.stat_digits)
    stat_str = sym_eq(ctx, :z, z_s)
    out["z"], out["stat_str"] = cell(ctx, z_s), stat_str
    pp = _set_p!(out, ctx, _reqf(raw, "p"))
    parts = String[stat_str, pp.clause]

    dv = _optf(raw, "diff")
    if !isnothing(dv)
        d_s = fmt_num(ctx, dv; digits = d_dig, signed = signed)
        out["diff"] = is_math_target(ctx) ? math_wrap(ctx, d_s * unit_math(ctx, unit)) : d_s * unit_text(ctx, unit)
    end
    se = _optf(raw, "se")
    isnothing(se) || (out["se"] = cell(ctx, fmt_num(ctx, se; digits = d_dig)))
    lo, hi = _optf(raw, "ci_low"), _optf(raw, "ci_high")
    if !isnothing(lo) && !isnothing(hi)
        out["ci"] = fmt_ci(ctx, lo, hi; digits = d_dig, signed = signed, unit = unit, prefix = false)
        out["ci_str"] = fmt_ci(ctx, lo, hi; digits = d_dig, signed = signed, unit = unit)
        _meta_bool(e, "show_ci") && push!(parts, out["ci_str"])
    end

    out[""] = join(parts, ", ")
    return out
end

# ── Regression coefficients & contrasts ─────────────────────────────────────────────────

function render_kind(::Val{:regression}, e::ReportEntry, ctx::RenderContext)
    raw, cfg = e.raw, ctx.cfg
    out = OrderedDict{String,String}()
    unit = _meta_str(e, "unit")
    signed = _meta_bool(e, "signed")
    std_coef = _meta_bool(e, "standardized")
    coef_sym = std_coef ? :beta : :b
    b_dig = _meta_int(e, "digits", cfg.stat_digits)
    skind = Symbol(something(_opt(raw, "stat_kind"), "z"))

    b_s = fmt_num(ctx, _reqf(raw, "b"); digits = b_dig, signed = signed)
    se_s = fmt_num(ctx, _reqf(raw, "se"); digits = b_dig)
    st_s = fmt_num(ctx, _reqf(raw, "stat"); digits = cfg.stat_digits)

    b_clause = sym_eq(ctx, coef_sym, b_s; unit = unit)
    se_clause = sym_eq(ctx, :SE, se_s)
    df_v = _optf(raw, "df")
    stat_clause = if skind === :t && !isnothing(df_v)
        out["df"] = fmt_df(ctx, df_v)
        sym_eq(ctx, :t, st_s; lhs = sym_with_df(ctx, :t, out["df"]))
    else
        sym_eq(ctx, skind, st_s)
    end
    pp = _set_p!(out, ctx, _reqf(raw, "p"))

    out["b"] = is_math_target(ctx) ? math_wrap(ctx, b_s * unit_math(ctx, unit)) : b_s * unit_text(ctx, unit)
    out["se"] = cell(ctx, se_s)
    out["stat"] = out[string(skind)] = cell(ctx, st_s)
    out["b_str"], out["se_str"], out["stat_str"] = b_clause, se_clause, stat_clause
    if std_coef
        out["beta"] = out["b"]
        out["beta_str"] = b_clause
    end
    out["stat_p_str"] = "$(stat_clause), $(pp.clause)"

    lo, hi = _optf(raw, "ci_low"), _optf(raw, "ci_high")
    if !isnothing(lo) && !isnothing(hi)
        out["ci"] = fmt_ci(ctx, lo, hi; digits = b_dig, signed = signed, unit = unit, prefix = false)
        out["ci_str"] = fmt_ci(ctx, lo, hi; digits = b_dig, signed = signed, unit = unit)
    end

    exp_sym = Symbol(something(_opt(raw, "exp_label"), "OR"))
    exp_v = _optf(raw, "exp_b")
    isnothing(exp_v) && (exp_v = _optf(raw, "or"))
    exp_str = nothing
    if !isnothing(exp_v)
        lc = lowercase(string(exp_sym))
        ev_s = fmt_num(ctx, exp_v; digits = cfg.es_digits)
        out[lc] = cell(ctx, ev_s)
        ev_eq = sym_eq(ctx, exp_sym, ev_s)
        out["$(lc)_eq"] = ev_eq
        elo = _optf(raw, "exp_ci_low"); isnothing(elo) && (elo = _optf(raw, "or_ci_low"))
        ehi = _optf(raw, "exp_ci_high"); isnothing(ehi) && (ehi = _optf(raw, "or_ci_high"))
        if !isnothing(elo) && !isnothing(ehi)
            out["$(lc)_ci"] = fmt_ci(ctx, elo, ehi; digits = cfg.es_digits, prefix = false)
            exp_str = "$(ev_eq), $(fmt_ci(ctx, elo, ehi; digits = cfg.es_digits))"
        else
            exp_str = ev_eq
        end
        out["$(lc)_str"] = exp_str
        if exp_sym !== :OR
            out["exp_b"] = out[lc]
            out["exp_str"] = exp_str
        end
    end

    parts = String[]
    ((_meta_bool(e, "show_or") || _meta_bool(e, "show_exp")) && !isnothing(exp_str)) && push!(parts, exp_str)
    push!(parts, b_clause)
    (_meta_bool(e, "show_ci") && haskey(out, "ci_str")) && push!(parts, out["ci_str"])
    append!(parts, (se_clause, stat_clause, pp.clause))
    out[""] = join(parts, ", ")
    return out
end

# ── Descriptive statistics ──────────────────────────────────────────────────────────────

function _fmt_pm_str(ctx::RenderContext, m_s::AbstractString, spread_s::AbstractString, unit::AbstractString)::String
    pm = _pm_op(ctx)
    if is_math_target(ctx)
        return "\$$(m_s) $(pm) $(spread_s)$(unit_math(ctx, unit))\$"
    end
    return "$(m_s) $(pm) $(spread_s)$(unit_text(ctx, unit))"
end

function _fmt_iqr_range_clause(ctx::RenderContext, q1_s::AbstractString, q3_s::AbstractString, unit::AbstractString)::String
    sym = symbol_markup(:IQR, ctx.target)
    if ctx.target === :latex
        return "\$$(sym) = $(q1_s)\\text{--}$(q3_s)$(unit_math(ctx, unit))\$"
    elseif ctx.target === :typst
        return "\$$(sym) = $(q1_s) \"–\" $(q3_s)$(unit_math(ctx, unit))\$"
    end
    return "$(sym) = $(q1_s)$(en_dash(ctx))$(q3_s)$(unit_text(ctx, unit))"
end

function render_kind(::Val{:descriptive}, e::ReportEntry, ctx::RenderContext)
    raw, cfg = e.raw, ctx.cfg
    out = OrderedDict{String,String}()
    dig = _meta_int(e, "digits", cfg.desc_digits)
    scale = Float64(something(_opt(e.meta, "scale"), 1.0))
    disp = Symbol(_meta_str(e, "display", "auto"))
    unit = _meta_str(e, "unit")
    signed = _meta_bool(e, "signed")
    num(x; s = false) = fmt_num(ctx, x * scale; digits = dig, signed = s)

    n = _opt(raw, "n")
    isnothing(n) || (out["n"] = fmt_int(ctx, n))

    m = _opt(raw, "mean")
    m_s = nothing
    if m isa Real
        m_s = num(Float64(m); s = signed)
        out["m"] = is_math_target(ctx) ? math_wrap(ctx, m_s * unit_math(ctx, unit)) : m_s * unit_text(ctx, unit)
        out["m_num"] = cell(ctx, m_s)
        out["m_str"] = sym_eq(ctx, :M, m_s; unit = unit)
    end
    for (k, sym) in (("sd", :SD), ("sem", :SEM))
        v = _optf(raw, k)
        isnothing(v) && continue
        v_s = num(v)
        out[k] = cell(ctx, v_s)
        out["$(k)_str"] = sym_eq(ctx, sym, v_s; unit = unit)
        if !isnothing(m_s)
            out["m_$(k)_str"] = "$(out["m_str"]), $(out["$(k)_str"])"
            pm_key = k == "sd" ? "m_pm_sd" : "m_pm_se"
            out[pm_key] = _fmt_pm_str(ctx, m_s, v_s, unit)
        end
    end
    haskey(out, "m_num") && haskey(out, "sd") && (out["m_sd_cell"] = "$(out["m_num"]) ($(out["sd"]))")

    mdn = _optf(raw, "median")
    if !isnothing(mdn)
        mdn_s = num(mdn; s = signed)
        out["mdn"] = cell(ctx, mdn_s)
        out["mdn_str"] = sym_eq(ctx, :Mdn, mdn_s; unit = unit)
        iqr = _optf(raw, "iqr")
        if !isnothing(iqr)
            out["iqr"] = cell(ctx, num(iqr))
            out["iqr_str"] = sym_eq(ctx, :IQR, num(iqr); unit = unit)
            out["mdn_iqr_str"] = "$(out["mdn_str"]), $(out["iqr_str"])"
        end
    end

    q1, q3 = _optf(raw, "q1"), _optf(raw, "q3")
    if !isnothing(q1) && !isnothing(q3)
        q1_s, q3_s = num(q1; s = signed), num(q3; s = signed)
        out["q1"], out["q3"] = cell(ctx, q1_s), cell(ctx, q3_s)
        out["iqr_range"] = "$(out["q1"])$(en_dash(ctx))$(out["q3"])" * unit_text(ctx, unit)
        out["iqr_range_str"] = _fmt_iqr_range_clause(ctx, q1_s, q3_s, unit)
        if haskey(out, "mdn_str")
            out["mdn_quartiles_str"] = "$(out["mdn_str"]), $(out["iqr_range_str"])"
            out["mdn_quartiles_cell"] = "$(out["mdn"]) ($(out["q1"])$(en_dash(ctx))$(out["q3"]))"
        end
    end

    vmin_raw, vmax_raw = _opt(raw, "min"), _opt(raw, "max")
    vmin, vmax = _optf(raw, "min"), _optf(raw, "max")
    if !isnothing(vmin) && !isnothing(vmax)
        int_range = (vmin_raw isa Integer) && (vmax_raw isa Integer) && scale == 1.0
        out["min"] = cell(ctx, int_range ? fmt_int(ctx, vmin_raw) : num(vmin; s = signed))
        out["max"] = cell(ctx, int_range ? fmt_int(ctx, vmax_raw) : num(vmax; s = signed))
        out["range"] = "$(out["min"])$(en_dash(ctx))$(out["max"])"
    end

    lo, hi = _optf(raw, "ci_low"), _optf(raw, "ci_high")
    if !isnothing(lo) && !isnothing(hi)
        out["ci"] = fmt_ci(ctx, lo * scale, hi * scale; digits = dig, signed = signed, prefix = false)
        out["ci_str"] = fmt_ci(ctx, lo * scale, hi * scale; digits = dig, signed = signed, unit = unit)
        if haskey(out, "m_str")
            out["m_ci_str"] = "$(out["m_str"]), $(out["ci_str"])"
            out["m_ci_cell"] = "$(out["m_num"]) $(out["ci"])"
        end
    end

    order = if disp === :auto
        ("m_sd_str", "m_ci_str", "m_sem_str", "m_str", "mdn_quartiles_str", "mdn_iqr_str", "mdn_str")
    else
        disp_map = Dict(
            :m_sd => "m_sd_str", :m_only => "m_str", :m_ci => "m_ci_str", :m_sem => "m_sem_str",
            :m_pm_sd => "m_pm_sd", :m_pm_se => "m_pm_se",
            :mdn_iqr => "mdn_iqr_str", :mdn_quartiles => "mdn_quartiles_str",
            :mdn_only => "mdn_str", :cell_m_sd => "m_sd_cell", :cell_mdn_quartiles => "mdn_quartiles_cell",
        )
        haskey(disp_map, disp) || throw(ArgumentError("Unsupported descriptive display mode :$disp"))
        (disp_map[disp], "m_sd_str", "m_str", "mdn_str")
    end
    root = findfirst(k -> haskey(out, k), collect(order))
    isnothing(root) && throw(ArgumentError("Descriptive entry needs at least a mean or median"))
    out[""] = out[order[root]]
    return out
end

# ── Proportions, ranges, scalars ────────────────────────────────────────────────────────

function render_kind(::Val{:proportion}, e::ReportEntry, ctx::RenderContext)
    raw = e.raw
    out = OrderedDict{String,String}()
    cnt, tot = _reqf(raw, "count"), _reqf(raw, "total")
    pct = something(_optf(raw, "pct"), tot > 0 ? 100.0 * cnt / tot : NaN)
    pct_num = fmt_num(ctx, pct; digits = _meta_int(e, "digits", 1), thousands = false)
    pct_sym = ctx.target === :latex ? "\\%" : "%"
    out["count"], out["total"] = fmt_int(ctx, cnt), fmt_int(ctx, tot)
    out["ratio"] = "$(out["count"])/$(out["total"])"
    out["pct_num"] = pct_num
    out["pct"] = "$(pct_num)$(pct_sym)"
    p = _optf(raw, "p")
    isnothing(p) || _set_p!(out, ctx, p)
    out[""] = "$(out["ratio"]) ($(out["pct"]))"
    return out
end

function render_kind(::Val{:range}, e::ReportEntry, ctx::RenderContext)
    raw, cfg = e.raw, ctx.cfg
    out = OrderedDict{String,String}()
    is_int = _meta_bool(e, "is_int")
    dig = _meta_int(e, "digits", cfg.desc_digits)
    bnd, sgn = _meta_bool(e, "bounded"), _meta_bool(e, "signed")
    f(x) = cell(ctx, is_int ? fmt_int(ctx, x) : fmt_num(ctx, x; digits = dig, bounded = bnd, signed = sgn))
    out["low"], out["high"] = f(_reqf(raw, "low")), f(_reqf(raw, "high"))
    out["span"] = "$(out["low"])$(en_dash(ctx))$(out["high"])"
    out[""] = out["span"] * unit_text(ctx, _meta_str(e, "unit"))
    return out
end

function render_kind(::Val{:scalar}, e::ReportEntry, ctx::RenderContext)
    v = e.raw["value"]
    out = OrderedDict{String,String}()
    unit = _meta_str(e, "unit")
    if v isa AbstractString
        out["val"] = out[""] = _meta_bool(e, "raw") ? String(v) : escape_text(ctx, v)
    elseif _meta_bool(e, "is_p")
        pp = _set_p!(out, ctx, Float64(v); label = Symbol(_meta_str(e, "p_label", "p")))
        out["val"] = pp.cell
        out[""] = pp.clause
    else
        s = _meta_bool(e, "is_int") ? fmt_int(ctx, v) :
            fmt_num(ctx, v; digits = _meta_int(e, "digits", ctx.cfg.stat_digits),
                    bounded = _meta_bool(e, "bounded"), signed = _meta_bool(e, "signed"))
        out["val"] = cell(ctx, s)
        out[""] = if is_math_target(ctx) && (!isempty(unit) && unit != "%" || out["val"] != s)
            math_wrap(ctx, s * unit_math(ctx, unit))
        else
            s * unit_text(ctx, unit)
        end
    end
    return out
end

# ── Correlations ────────────────────────────────────────────────────────────────────────

function render_kind(::Val{:correlation}, e::ReportEntry, ctx::RenderContext)
    raw, cfg = e.raw, ctx.cfg
    out = OrderedDict{String,String}()
    meth = string(something(_opt(raw, "method"), "pearson"))
    sym = meth == "spearman" ? :rho : (meth == "kendall" ? :tau : :r)
    dig = _meta_int(e, "digits", cfg.stat_digits)
    r_s = fmt_num(ctx, _reqf(raw, "r"); digits = dig, bounded = true)
    out["r"] = out[string(sym)] = cell(ctx, r_s)

    df_v = _optf(raw, "df")
    isnothing(df_v) || (out["df"] = fmt_df(ctx, df_v))
    n_v = _opt(raw, "n")
    isnothing(n_v) || (out["n"] = fmt_int(ctx, n_v))
    stat_str = haskey(out, "df") ? sym_eq(ctx, sym, r_s; lhs = sym_with_df(ctx, sym, out["df"])) : sym_eq(ctx, sym, r_s)
    out["stat_str"] = stat_str
    pp = _set_p!(out, ctx, _reqf(raw, "p"))

    lo, hi = _optf(raw, "ci_low"), _optf(raw, "ci_high")
    if !isnothing(lo) && !isnothing(hi)
        out["ci"] = fmt_ci(ctx, lo, hi; digits = dig, bounded = true, prefix = false)
        out["ci_str"] = fmt_ci(ctx, lo, hi; digits = dig, bounded = true)
    end
    parts = String[(_meta_bool(e, "partial") ? "partial " : "") * stat_str, pp.clause]
    (_meta_bool(e, "show_ci") && haskey(out, "ci_str")) && push!(parts, out["ci_str"])
    out[""] = join(parts, ", ")
    return out
end

# ── Bayes factor ────────────────────────────────────────────────────────────────────────

function render_kind(::Val{:bayes_factor}, e::ReportEntry, ctx::RenderContext)
    out = OrderedDict{String,String}()
    bfs = _bf_pair(e.raw)
    isnothing(bfs) && (bfs = (bf01 = NaN, bf10 = NaN))
    _set_bf!(out, ctx, bfs, _meta_int(e, "digits", ctx.cfg.es_digits))
    out[""] = _meta_str(e, "orientation", "bf01") == "bf10" ? out["bf10_str"] : out["bf01_str"]
    return out
end

# ── Chi-square ──────────────────────────────────────────────────────────────────────────

function render_kind(::Val{:chisq}, e::ReportEntry, ctx::RenderContext)
    raw, cfg = e.raw, ctx.cfg
    out = OrderedDict{String,String}()
    df_s = fmt_df(ctx, _reqf(raw, "df"))
    c_s = fmt_num(ctx, _reqf(raw, "chisq"); digits = cfg.stat_digits)
    n_v = _opt(raw, "n")
    inside = df_s
    if !isnothing(n_v)
        out["n"] = fmt_int(ctx, n_v)
        inside = "$(df_s), $(symbol_markup(:N, ctx.target)) = $(out["n"])"
    end
    out["df"], out["chisq"] = df_s, cell(ctx, c_s)
    out["stat_str"] = sym_eq(ctx, :chisq, c_s; lhs = sym_with_df(ctx, :chisq, inside))
    pp = _set_p!(out, ctx, _reqf(raw, "p"))
    parts = String[out["stat_str"], pp.clause]

    for (k, sym, bnd) in (("V", :V, true), ("phi", :phi, true), ("w", :w, false))
        ev = _optf(raw, k)
        isnothing(ev) && continue
        es_s = fmt_num(ctx, ev; digits = cfg.es_digits, bounded = bnd)
        out["es"] = out[k] = cell(ctx, es_s)
        out["es_str"] = sym_eq(ctx, sym, es_s)
        push!(parts, out["es_str"])
        break
    end

    out[""] = join(parts, ", ")
    return out
end

# ── Bayesian posterior summary ──────────────────────────────────────────────────────────

function _fmt_bayes_interval(
    ctx::RenderContext,
    lo::Real,
    hi::Real,
    lbl::AbstractString,
    level::Real;
    digits::Integer,
    signed::Bool = false,
    unit::AbstractString = "",
    prefix::Bool = true,
)::String
    cfg = ctx.cfg
    lo_s = fmt_num(ctx, lo; digits = digits, signed = signed)
    hi_s = fmt_num(ctx, hi; digits = digits, signed = signed)
    bL, bR = cfg.ci_brackets
    pos = cfg.ci_unit_position
    bracket = if is_math_target(ctx)
        um = unit_math(ctx, unit)
        sep = _ci_sep_math(ctx)
        pos === :outside ? "\$$(bL)$(lo_s)$(sep)$(hi_s)$(bR)$(um)\$" :
        pos === :both    ? "\$$(bL)$(lo_s)$(um)$(sep)$(hi_s)$(um)$(bR)\$" :
                           "\$$(bL)$(lo_s)$(sep)$(hi_s)$(um)$(bR)\$"
    else
        ut = unit_text(ctx, unit)
        pos === :outside ? "$(bL)$(lo_s)$(cfg.ci_sep)$(hi_s)$(bR)$(ut)" :
        pos === :both    ? "$(bL)$(lo_s)$(ut)$(cfg.ci_sep)$(hi_s)$(ut)$(bR)" :
                           "$(bL)$(lo_s)$(cfg.ci_sep)$(hi_s)$(ut)$(bR)"
    end
    prefix || return bracket
    pct = round(Int, 100 * Float64(level))
    pct_tok = ctx.target === :latex ? "$(pct)\\%" : "$(pct)%"
    return "$(pct_tok) $(lbl) " * bracket
end

function render_kind(::Val{:posterior}, e::ReportEntry, ctx::RenderContext)
    raw, cfg = e.raw, ctx.cfg
    out = OrderedDict{String,String}()
    unit = _meta_str(e, "unit")
    signed = _meta_bool(e, "signed")
    dig = _meta_int(e, "digits", cfg.stat_digits)
    parts = String[]

    mdn = _optf(raw, "median")
    mn = _optf(raw, "mean")
    if !isnothing(mdn)
        ms = fmt_num(ctx, mdn; digits = dig, signed = signed)
        out["mdn"] = _fmt_val_unit(ctx, ms, unit)
        out["mdn_str"] = sym_eq(ctx, :Mdn, ms; unit = unit)
    end
    if !isnothing(mn)
        ms = fmt_num(ctx, mn; digits = dig, signed = signed)
        out["m"] = _fmt_val_unit(ctx, ms, unit)
        out["m_str"] = sym_eq(ctx, :M, ms; unit = unit)
    end
    if haskey(out, "mdn_str")
        out["est"] = out["mdn"]
        out["est_str"] = out["mdn_str"]
        push!(parts, out["mdn_str"])
    elseif haskey(out, "m_str")
        out["est"] = out["m"]
        out["est_str"] = out["m_str"]
        push!(parts, out["m_str"])
    end

    lvl = Float64(something(_opt(e.meta, "interval_level"), cfg.ci_level))
    hlo, hhi = _optf(raw, "hdi_low"), _optf(raw, "hdi_high")
    if !isnothing(hlo) && !isnothing(hhi)
        out["hdi"] = _fmt_bayes_interval(ctx, hlo, hhi, "HDI", lvl; digits = dig, signed = signed, unit = unit, prefix = false)
        out["hdi_str"] = _fmt_bayes_interval(ctx, hlo, hhi, "HDI", lvl; digits = dig, signed = signed, unit = unit, prefix = true)
        push!(parts, out["hdi_str"])
    end
    clo, chi = _optf(raw, "cri_low"), _optf(raw, "cri_high")
    if !isnothing(clo) && !isnothing(chi)
        out["cri"] = _fmt_bayes_interval(ctx, clo, chi, "CrI", lvl; digits = dig, signed = signed, unit = unit, prefix = false)
        out["cri_str"] = _fmt_bayes_interval(ctx, clo, chi, "CrI", lvl; digits = dig, signed = signed, unit = unit, prefix = true)
        !haskey(out, "hdi_str") && push!(parts, out["cri_str"])
    end

    pct_sym = ctx.target === :latex ? "\\%" : "%"
    pd_v = _optf(raw, "pd")
    if !isnothing(pd_v)
        pd_pct = pd_v <= 1.0 ? 100.0 * pd_v : pd_v
        pd_s = fmt_num(ctx, pd_pct; digits = 1, thousands = false)
        out["pd"] = "$(pd_s)$(pct_sym)"
        out["pd_str"] = sym_eq(ctx, :pd, pd_s; unit = "%")
        _meta_bool(e, "show_pd", true) && push!(parts, out["pd_str"])
    end

    rope_v = _optf(raw, "rope")
    if !isnothing(rope_v)
        rp_pct = rope_v <= 1.0 ? 100.0 * rope_v : rope_v
        rp_s = fmt_num(ctx, rp_pct; digits = 1, thousands = false)
        out["rope"] = "$(rp_s)$(pct_sym)"
        out["rope_str"] = sym_eq(ctx, :ROPE, rp_s; unit = "%")
        _meta_bool(e, "show_rope", false) && push!(parts, out["rope_str"])
    end

    rhat_v = _optf(raw, "rhat")
    if !isnothing(rhat_v)
        rh_s = fmt_num(ctx, rhat_v; digits = 3)
        out["rhat"] = cell(ctx, rh_s)
        out["rhat_str"] = sym_eq(ctx, :Rhat, rh_s)
        _meta_bool(e, "show_rhat", false) && push!(parts, out["rhat_str"])
    end

    ess_v = _optf(raw, "ess")
    if !isnothing(ess_v)
        es_s = fmt_int(ctx, ess_v)
        out["ess"] = es_s
        out["ess_str"] = sym_eq(ctx, :ESS, es_s)
        _meta_bool(e, "show_ess", false) && push!(parts, out["ess_str"])
    end

    isempty(parts) && throw(ArgumentError("Posterior entry requires at least one of median, mean, hdi, cri, pd, rope, rhat, or ess"))
    out[""] = join(parts, ", ")
    return out
end

# ── Generic statistic (any symbol: H, U, W, ICC, AUC, d′, …) ───────────────────────────

function render_kind(::Val{:stat}, e::ReportEntry, ctx::RenderContext)
    raw, cfg = e.raw, ctx.cfg
    out = OrderedDict{String,String}()
    sym = Symbol(raw["stat"])
    unit = _meta_str(e, "unit")
    bounded = is_bounded_symbol(sym)
    val = _reqf(raw, "value")
    dig = _meta_int(e, "digits", (isfinite(val) && isinteger(val) && !bounded) ? 0 : cfg.stat_digits)
    v_s = fmt_num(ctx, val; digits = dig, bounded = bounded, signed = _meta_bool(e, "signed"))

    df = _opt(raw, "df")
    lhs = nothing
    if !isnothing(df)
        dfs = df isa AbstractVector ? [Float64(x) for x in df] : Float64(df)
        out["df"] = dfs isa Vector ? join((fmt_df(ctx, x) for x in dfs), ", ") : fmt_df(ctx, dfs)
        lhs = sym_with_df(ctx, sym, out["df"])
    end
    stat_str = sym_eq(ctx, sym, v_s; unit = unit, lhs = lhs)
    out["val"] = out[string(sym)] = cell(ctx, v_s)
    sym === :W_sw && (out["W"] = out["val"])
    out["stat_str"] = stat_str
    parts = String[stat_str]

    lo, hi = _optf(raw, "ci_low"), _optf(raw, "ci_high")
    if !isnothing(lo) && !isnothing(hi)
        out["ci"] = fmt_ci(ctx, lo, hi; digits = dig, bounded = bounded, unit = unit, prefix = false)
        out["ci_str"] = fmt_ci(ctx, lo, hi; digits = dig, bounded = bounded, unit = unit)
        push!(parts, out["ci_str"])
    end

    extra = _opt(raw, "extra")
    if extra isa AbstractDict
        for (k, v) in extra
            xs = Symbol(k)
            x_s = fmt_num(ctx, v; digits = cfg.stat_digits, bounded = is_bounded_symbol(xs))
            out[string(k)] = cell(ctx, x_s)
            out["$(k)_str"] = sym_eq(ctx, xs, x_s)
            push!(parts, out["$(k)_str"])
        end
    end

    p = _opt(raw, "p")
    if p isa Real
        push!(parts, _set_p!(out, ctx, p).clause)
    end

    es = _opt(raw, "es")
    if es isa Real
        es_sym = Symbol(something(_opt(raw, "es_name"), "es"))
        es_b = is_bounded_symbol(es_sym)
        es_s = fmt_num(ctx, es; digits = es_b ? cfg.eta_digits : cfg.es_digits, bounded = es_b)
        out["es"] = cell(ctx, es_s)
        out["es_str"] = sym_eq(ctx, es_sym, es_s)
        push!(parts, out["es_str"])
    end

    out[""] = join(parts, ", ")
    return out
end

# ── Rich MIME display for ReportEntry (REPL, Pluto, Jupyter, Quarto-Julia) ──────────────

function _safe_render_entry(e::ReportEntry, target::Symbol)::String
    try
        return render_entry_map(e, APA7(); target = target)[""]
    catch
        return "ReportEntry(:$(e.kind), $(length(e.raw)) raw keys)"
    end
end

Base.show(io::IO, e::ReportEntry) = print(io, "ReportEntry(:$(e.kind), ", repr(_safe_render_entry(e, :text)), ")")
Base.show(io::IO, ::MIME"text/plain", e::ReportEntry) = print(io, _safe_render_entry(e, :text))
Base.show(io::IO, ::MIME"text/html", e::ReportEntry) = print(io, _safe_render_entry(e, :html))
Base.show(io::IO, ::MIME"text/markdown", e::ReportEntry) = print(io, _safe_render_entry(e, :markdown))
Base.show(io::IO, ::MIME"text/latex", e::ReportEntry) = print(io, _safe_render_entry(e, :latex))
