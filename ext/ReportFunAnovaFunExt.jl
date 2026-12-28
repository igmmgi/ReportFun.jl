module ReportFunAnovaFunExt

using AnovaFun
using ReportFun
using ReportFun: OrderedDict, ReportEntry, ReportStore

function _anova_row_to_entry(aov::AnovaFun.AnovaResult, row)::ReportEntry
    raw = OrderedDict{String,Any}(
        "dfn" => Float64(row.DFn),
        "dfd" => Float64(row.DFd),
        "F" => Float64(row.F),
        "p" => Float64(row.p),
        "n_id" => Int(AnovaFun.n_id(aov)),
    )
    hasproperty(row, :SSn) && !ismissing(row.SSn) && (raw["ssn"] = Float64(row.SSn))
    hasproperty(row, :SSd) && !ismissing(row.SSd) && (raw["ssd"] = Float64(row.SSd))
    hasproperty(row, :MSE) && !ismissing(row.MSE) && (raw["mse"] = Float64(row.MSE))
    hasproperty(row, :η²ₚ) && !ismissing(row.η²ₚ) && (raw["etap2"] = Float64(row.η²ₚ))
    hasproperty(row, :η²G) && !ismissing(row.η²G) && (raw["etag2"] = Float64(row.η²G))
    hasproperty(row, :η²) && !ismissing(row.η²) && (raw["eta2"] = Float64(row.η²))
    hasproperty(row, :ω²) && !ismissing(row.ω²) && (raw["omega2"] = Float64(row.ω²))
    if hasproperty(row, :ε) && !ismissing(row.ε) && isfinite(Float64(row.ε))
        raw["epsilon"] = Float64(row.ε)
    end

    meta = OrderedDict{String,Any}(
        "effect" => string(row.Effect),
        "dv" => string(aov.dv),
        "design" => string(AnovaFun.design_type(aov)),
    )
    return ReportEntry(:anova, raw; meta = meta)
end

function _find_anova_row(aov::AnovaFun.AnovaResult, effect::Union{AbstractString,Symbol})
    eff_str = string(effect)
    for r in eachrow(aov.table)
        string(r.Effect) == eff_str && return r
    end
    norm_target = replace(lowercase(strip(eff_str)), r"\s*[\*×:]\s*" => " × ")
    for r in eachrow(aov.table)
        norm_r = replace(lowercase(strip(string(r.Effect))), r"\s*[\*×:]\s*" => " × ")
        norm_r == norm_target && return r
    end
    throw(ArgumentError("Effect '$eff_str' not found in AnovaResult table (available: $(collect(aov.table.Effect)))"))
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    aov::AnovaFun.AnovaResult;
    effect::Union{AbstractString,Symbol,Nothing} = nothing,
    effect_map::Union{AbstractDict,Nothing} = nothing,
    include_intercept::Bool = false,
)
    if !isnothing(effect)
        row = _find_anova_row(aov, effect)
        ReportFun._put_entry!(store, key, _anova_row_to_entry(aov, row))
        return aov
    end
    for r in eachrow(aov.table)
        eff = string(r.Effect)
        (!include_intercept && eff == "Intercept") && continue
        suffix = if !isnothing(effect_map) && haskey(effect_map, eff)
            String(effect_map[eff])
        else
            ReportFun._slugify(eff)
        end
        full_k = isempty(key) ? suffix : "$(key).$(suffix)"
        ReportFun._put_entry!(store, full_k, _anova_row_to_entry(aov, r))
    end
    return aov
end

function _emmeans_row_to_entry(r, effect::AbstractString, level::AbstractString, unit::AbstractString, signed::Bool, digits, display::Symbol)::ReportEntry
    raw = OrderedDict{String,Any}("mean" => Float64(r.Mean))
    hasproperty(r, :N) && !ismissing(r.N) && (raw["n"] = Int(r.N))
    hasproperty(r, :SD) && !ismissing(r.SD) && (raw["sd"] = Float64(r.SD))
    hasproperty(r, :SE) && !ismissing(r.SE) && (raw["sem"] = Float64(r.SE))
    hasproperty(r, :Lower) && !ismissing(r.Lower) && (raw["ci_low"] = Float64(r.Lower))
    hasproperty(r, :Upper) && !ismissing(r.Upper) && (raw["ci_high"] = Float64(r.Upper))

    meta = OrderedDict{String,Any}(
        "scale" => 1.0,
        "unit" => String(unit),
        "signed" => signed,
        "display" => string(display),
        "effect" => string(effect),
        "level" => string(level),
    )
    !isnothing(digits) && (meta["digits"] = digits)
    return ReportEntry(:descriptive, raw; meta = meta)
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    em::AnovaFun.EmmeansResult;
    factor::Union{AbstractString,Symbol,Nothing} = nothing,
    level::Union{AbstractString,Symbol,Nothing} = nothing,
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Int,Nothing} = nothing,
    display::Symbol = :m_ci,
)
    if !isnothing(factor) || !isnothing(level)
        (isnothing(factor) || isnothing(level)) &&
            throw(ArgumentError("Provide both `factor` and `level` to select a single EmmeansResult cell"))
        f_s, l_s = string(factor), string(level)
        idx = findfirst(r -> string(r.Effect) == f_s && string(r.Level) == l_s, eachrow(em.means))
        isnothing(idx) && throw(ArgumentError("Factor '$f_s' level '$l_s' not found in EmmeansResult"))
        ReportFun._put_entry!(store, key, _emmeans_row_to_entry(em.means[idx, :], f_s, l_s, unit, signed, digits, display))
        return em
    end
    for r in eachrow(em.means)
        eff, lvl = string(r.Effect), string(r.Level)
        full_k = isempty(key) ? "$(ReportFun._slugify(eff)).$(ReportFun._slugify(lvl))" :
                                "$(key).$(ReportFun._slugify(eff)).$(ReportFun._slugify(lvl))"
        ReportFun._put_entry!(store, full_k, _emmeans_row_to_entry(r, eff, lvl, unit, signed, digits, display))
    end
    return em
end

function _pairwise_row_to_entry(r, adjusted::Bool, unit::AbstractString, signed::Bool, digits)::ReportEntry
    p_val = (adjusted && hasproperty(r, :p_adj) && !ismissing(r.p_adj)) ? Float64(r.p_adj) : Float64(r.p)
    raw = OrderedDict{String,Any}(
        "df" => Float64(r.df),
        "t" => Float64(r.t),
        "p" => p_val,
        "diff" => Float64(r.Estimate),
        "se" => Float64(r.SE),
    )
    hasproperty(r, :Lower) && !ismissing(r.Lower) && (raw["ci_low"] = Float64(r.Lower))
    hasproperty(r, :Upper) && !ismissing(r.Upper) && (raw["ci_high"] = Float64(r.Upper))

    meta = OrderedDict{String,Any}(
        "unit" => String(unit),
        "signed" => signed,
        "contrast" => string(r.Contrast),
        "adjusted" => adjusted,
    )
    !isnothing(digits) && (meta["digits"] = digits)
    return ReportEntry(:ttest, raw; meta = meta)
end

_row_context(r) = (hasproperty(r, :Context) && !ismissing(r.Context)) ? strip(string(r.Context)) : ""

function _ctx_values(c::AbstractString)::Vector{String}
    parts = [strip(p) for p in split(c, ",") if !isempty(strip(p))]
    return [contains(p, "=") ? String(strip(last(split(p, "="; limit = 2)))) : String(p) for p in parts]
end

function _strip_ctx_from_side(side::AbstractString, ctx_vals::Vector{String})::String
    isempty(ctx_vals) && return String(strip(side))
    toks = [String(strip(t)) for t in split(side, ",") if !isempty(strip(t))]
    kept = String[]
    rem = copy(ctx_vals)
    for t in toks
        j = findfirst(==(t), rem)
        if isnothing(j)
            push!(kept, t)
        else
            deleteat!(rem, j)
        end
    end
    return isempty(kept) ? String(strip(side)) : join(kept, ", ")
end

function _contrast_slug(contrast::AbstractString, ctx_vals::Vector{String})::String
    parts = split(strip(contrast), r"\s+-\s+")
    cleaned = [_strip_ctx_from_side(p, ctx_vals) for p in parts]
    return join((ReportFun._slugify(p) for p in cleaned), "_vs_")
end

function _pairwise_suffixes(tbl)::Vector{String}
    n = size(tbl, 1)
    ctxs = [_row_context(r) for r in eachrow(tbl)]
    cons = [strip(string(r.Contrast)) for r in eachrow(tbl)]
    ctx_vals = [_ctx_values(c) for c in ctxs]
    short_ctxs = [isempty(vs) ? "" : ReportFun._slugify(join(vs, "_")) for vs in ctx_vals]
    short_cons = [_contrast_slug(cons[i], ctx_vals[i]) for i in 1:n]

    # 1) One contrast per context (e.g. 2-level simple effects): use the context level directly
    if all(!isempty, short_ctxs) && length(unique(short_ctxs)) == n
        return short_ctxs
    end
    # 2) Multiple contrasts per context (e.g. 3+ level simple effects): <context>.<contrast>
    if all(!isempty, short_ctxs)
        cand = ["$(short_ctxs[i]).$(short_cons[i])" for i in 1:n]
        length(unique(cand)) == n && return cand
    end
    # 3) Full context (if any) + contrast
    full = [isempty(ctxs[i]) ? short_cons[i] : "$(ReportFun._slugify(ctxs[i])).$(short_cons[i])" for i in 1:n]
    length(unique(full)) == n && return full
    # 4) Fallback if a table has duplicate labels
    seen = Dict{String,Int}()
    return [
        begin
            k = get(seen, s, 0) + 1
            seen[s] = k
            k == 1 ? s : "$(s)_$(k)"
        end
        for s in full
    ]
end

function _match_context(row_ctx::AbstractString, target::AbstractString)::Bool
    t = strip(target)
    row_ctx == t && return true
    lowercase(row_ctx) == lowercase(t) && return true
    vals = _ctx_values(row_ctx)
    return lowercase(join(vals, ", ")) == lowercase(t) || ReportFun._slugify(join(vals, "_")) == ReportFun._slugify(t)
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    pw::AnovaFun.PairwiseResult;
    contrast::Union{AbstractString,Nothing} = nothing,
    context::Union{AbstractString,Nothing} = nothing,
    adjusted::Bool = true,
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Int,Nothing} = nothing,
)
    if !isnothing(contrast) || !isnothing(context)
        matches = findall(eachrow(pw.table)) do r
            c_ok = isnothing(contrast) || (strip(string(r.Contrast)) == strip(contrast))
            ctx_ok = isnothing(context) || _match_context(_row_context(r), context)
            c_ok && ctx_ok
        end
        isempty(matches) && throw(ArgumentError(
            "No matching row in PairwiseResult (contrast=$(repr(contrast)), context=$(repr(context)))",
        ))
        length(matches) > 1 && throw(ArgumentError(
            "Multiple rows match context=$(repr(context)) in PairwiseResult; also specify `contrast` " *
            "(matches: $([string(pw.table[i, :Contrast]) for i in matches]))",
        ))
        ReportFun._put_entry!(store, key, _pairwise_row_to_entry(pw.table[only(matches), :], adjusted, unit, signed, digits))
        return pw
    end
    suffixes = _pairwise_suffixes(pw.table)
    for (r, suffix) in zip(eachrow(pw.table), suffixes)
        full_k = isempty(key) ? suffix : "$(key).$(suffix)"
        ReportFun._put_entry!(store, full_k, _pairwise_row_to_entry(r, adjusted, unit, signed, digits))
    end
    return pw
end

end # module ReportFunAnovaFunExt
