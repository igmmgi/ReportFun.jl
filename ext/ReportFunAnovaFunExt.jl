module ReportFunAnovaFunExt

using AnovaFun
using ReportFun
using ReportFun: OrderedDict, ReportEntry, ReportStore, ReportTable, ReportRef, TableGroupRow, RichText

_norm_effect(s::AbstractString) = replace(lowercase(strip(String(s))), r"\s*[\*×:]\s*" => " × ")

function _mauchly_lookup(sphericity)
    isnothing(sphericity) && return nothing
    d = Dict{String,Tuple{Float64,Float64}}()
    for r in eachrow(sphericity)
        hasproperty(r, :Effect) && hasproperty(r, :W) && hasproperty(r, :p) ||
            throw(ArgumentError("`sphericity` table must have columns :Effect, :W, and :p (as returned by AnovaFun.sphericity_check)"))
        w, p = Float64(r.W), Float64(r.p)
        (isfinite(w) && isfinite(p)) && (d[_norm_effect(string(r.Effect))] = (w, p))
    end
    return d
end

function _anova_row_to_entry(
    aov::AnovaFun.AnovaResult,
    row;
    epsilon_type::Symbol = :generic,
    show_eps::Symbol = :auto,
    jackknife::Bool = false,
    mauchly::Union{Tuple{Float64,Float64},Nothing} = nothing,
)::ReportEntry
    epsilon_type in (:generic, :GG, :HF) ||
        throw(ArgumentError("`epsilon_type` must be :generic, :GG, or :HF, got :$epsilon_type"))
    show_eps in (:auto, :always, :never) ||
        throw(ArgumentError("`show_eps` must be :auto, :always, or :never, got :$show_eps"))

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
    if !isnothing(mauchly)
        raw["mauchly_w"] = mauchly[1]
        raw["mauchly_p"] = mauchly[2]
    end

    meta = OrderedDict{String,Any}(
        "effect" => string(row.Effect),
        "dv" => string(aov.dv),
        "design" => string(AnovaFun.design_type(aov)),
    )
    epsilon_type === :generic || (meta["epsilon_type"] = string(epsilon_type))
    show_eps === :auto || (meta["show_eps"] = string(show_eps))
    jackknife && (meta["jackknife"] = true)
    return ReportEntry(:anova, raw; meta = meta)
end

function _find_anova_row(aov::AnovaFun.AnovaResult, effect::Union{AbstractString,Symbol})
    eff_str = string(effect)
    for r in eachrow(aov.table)
        string(r.Effect) == eff_str && return r
    end
    norm_target = _norm_effect(eff_str)
    for r in eachrow(aov.table)
        _norm_effect(string(r.Effect)) == norm_target && return r
    end
    throw(ArgumentError("Effect '$eff_str' not found in AnovaResult table (available: $(collect(aov.table.Effect)))"))
end

function _effect_suffix(eff::AbstractString, effect_map::Union{AbstractDict,Nothing})::String
    if !isnothing(effect_map) && haskey(effect_map, eff)
        return String(effect_map[eff])
    end
    return ReportFun._slugify(eff)
end

function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    aov::AnovaFun.AnovaResult;
    effect::Union{AbstractString,Symbol,Nothing} = nothing,
    effect_map::Union{AbstractDict,Nothing} = nothing,
    include_intercept::Bool = false,
    epsilon_type::Symbol = :generic,
    show_eps::Symbol = :auto,
    jackknife::Bool = false,
    sphericity = nothing,
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
)
    mlook = _mauchly_lookup(sphericity)
    lookup_m(eff) = isnothing(mlook) ? nothing : get(mlook, _norm_effect(eff), nothing)

    if !isnothing(effect)
        row = _find_anova_row(aov, effect)
        eff = string(row.Effect)
        ReportFun._put_entry!(
            store, key,
            _anova_row_to_entry(aov, row; epsilon_type, show_eps, jackknife, mauchly = lookup_m(eff)),
        )
    else
        for r in eachrow(aov.table)
            eff = string(r.Effect)
            (!include_intercept && eff == "Intercept") && continue
            suffix = _effect_suffix(eff, effect_map)
            full_k = isempty(key) ? suffix : "$(key).$(suffix)"
            ReportFun._put_entry!(
                store, full_k,
                _anova_row_to_entry(aov, r; epsilon_type, show_eps, jackknife, mauchly = lookup_m(eff)),
            )
        end
    end

    if table !== false
        tname = table === true ? (isempty(key) ? "anova" : String(key)) : String(table)
        tbl = ReportTable(
            tname, aov;
            include_intercept = include_intercept,
            epsilon_type = epsilon_type,
            jackknife = jackknife,
            ref_prefix = isnothing(effect) ? key : nothing,
            ref_map = effect_map,
            style = store.style,
            table_kwargs...,
        )
        ReportFun._put_table!(store, tbl)
    end
    return aov
end

# ── ReportTable builders for AnovaResult (single & stacked multi-ANOVA) ─────────────────

const _ANOVA_ES_COLS = (
    :etap2 => (:η²ₚ, "partial ", :etap2),
    :etag2 => (:η²G, "generalized ", :etag2),
    :eta2 => (:η², "", :eta2),
    :omega2 => (:ω², "", :omega2),
)

function _pick_anova_table_es(all_rows, cfg::ReportFun.CustomStyle)
    pref = cfg.anova_effect_size
    pref === :none && return nothing
    candidates = pref === :auto ? _ANOVA_ES_COLS : filter(p -> p.first === pref, collect(_ANOVA_ES_COLS))
    for (_, (col, desc, sym)) in candidates
        if any(r -> hasproperty(r, col) && !ismissing(getproperty(r, col)), all_rows)
            return (col = col, desc = desc, sym = sym)
        end
    end
    return nothing
end

function _build_anova_table(
    name::AbstractString,
    groups::Vector{Pair{Union{String,Nothing},AnovaFun.AnovaResult}};
    effect_map::Union{AbstractDict,Nothing} = nothing,
    include_intercept::Bool = false,
    include_ss::Bool = false,
    include_mse::Bool = false,
    include_es::Bool = true,
    include_eps::Union{Bool,Symbol} = :auto,
    epsilon_type::Symbol = :generic,
    jackknife::Bool = false,
    df_mode::Symbol = :auto,
    include_stars::Union{Bool,Symbol} = false,
    ref_prefix::Union{AbstractString,Nothing} = nothing,
    ref_map::Union{AbstractDict,Nothing} = nothing,
    caption = "",
    label::AbstractString = "",
    note = :auto,
    style::ReportFun.AbstractReportStyle = APA7(),
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    kwargs...,
)::ReportTable
    isempty(groups) && throw(ArgumentError("AnovaResult ReportTable requires at least one ANOVA"))
    df_mode in (:auto, :header, :column, :split) ||
        throw(ArgumentError("`df_mode` must be :auto, :header, :column, or :split, got :$df_mode"))
    epsilon_type in (:generic, :GG, :HF) ||
        throw(ArgumentError("`epsilon_type` must be :generic, :GG, or :HF, got :$epsilon_type"))
    stars_mode = ReportFun._check_stars_mode(include_stars)
    cfg = ReportFun.style_config(style)

    grouped_rows = Vector{Pair{Union{String,Nothing},Vector{Any}}}()
    all_rows = Any[]
    for (glbl, aov) in groups
        rlist = Any[]
        for r in eachrow(aov.table)
            (!include_intercept && string(r.Effect) == "Intercept") && continue
            push!(rlist, r)
            push!(all_rows, r)
        end
        push!(grouped_rows, glbl => rlist)
    end
    isempty(all_rows) && throw(ArgumentError("No ANOVA rows remain to build ReportTable"))

    f_sym = jackknife ? :Fc : :F
    d1_0, d2_0 = Float64(first(all_rows).DFn), Float64(first(all_rows).DFd)
    uniform_df = all(r -> abs(Float64(r.DFn) - d1_0) < 1e-9 && abs(Float64(r.DFd) - d2_0) < 1e-9, all_rows)
    eff_df_mode = if df_mode === :auto || df_mode === :header
        uniform_df ? :header : :column
    else
        df_mode
    end

    es_info = include_es ? _pick_anova_table_es(all_rows, cfg) : nothing
    show_ss = include_ss && any(r -> hasproperty(r, :SSn) && hasproperty(r, :SSd), all_rows)
    show_mse = include_mse && any(r -> hasproperty(r, :MSE), all_rows)
    show_eps_col = if include_eps === true
        any(r -> hasproperty(r, :ε), all_rows)
    elseif include_eps === :auto
        any(r -> hasproperty(r, :ε) && !ismissing(r.ε) && isfinite(Float64(r.ε)) && Float64(r.ε) < 1.0 - 1e-9, all_rows)
    elseif include_eps === false
        false
    else
        throw(ArgumentError("`include_eps` must be :auto, true, or false, got $(repr(include_eps))"))
    end
    eps_sym = epsilon_type === :GG ? :eps_gg : (epsilon_type === :HF ? :eps_hf : :eps)

    hdrs = Any["Effect"]
    al = Symbol[:l]
    if eff_df_mode === :column
        push!(hdrs, :df); push!(al, :r)
    elseif eff_df_mode === :split
        push!(hdrs, :df1, :df2); push!(al, :r, :r)
    end
    if show_ss
        push!(hdrs, "SSn", "SSd"); push!(al, :r, :r)
    end
    if show_mse
        push!(hdrs, :MSE); push!(al, :r)
    end
    push!(hdrs, eff_df_mode === :header ? (f_sym => (d1_0, d2_0)) : f_sym); push!(al, :r)
    push!(hdrs, :p); push!(al, :r)
    if stars_mode === :column
        push!(hdrs, ""); push!(al, :l)
    end
    if !isnothing(es_info)
        push!(hdrs, es_info.sym); push!(al, :r)
    end
    if show_eps_col
        push!(hdrs, eps_sym); push!(al, :r)
    end

    use_refs = !isnothing(ref_prefix) && length(groups) == 1
    rows = Any[]
    ind = Bool[]
    for (glbl, rlist) in grouped_rows
        is_grouped = !isnothing(glbl)
        if is_grouped
            push!(rows, TableGroupRow(glbl))
            push!(ind, false)
        end
        for r in rlist
            eff = string(r.Effect)
            disp_eff = (!isnothing(effect_map) && haskey(effect_map, eff)) ? effect_map[eff] : eff
            ek = if use_refs
                suf = _effect_suffix(eff, ref_map)
                isempty(ref_prefix) ? suf : "$(ref_prefix).$(suf)"
            else
                ""
            end

            cells = Any[disp_eff]
            if eff_df_mode === :column
                push!(cells, use_refs ? ReportRef("$(ek).df") : ReportFun._df_pair_cell(r.DFn, r.DFd))
            elseif eff_df_mode === :split
                push!(cells, use_refs ? ReportRef("$(ek).df1") : ReportFun._num_cell(r.DFn; is_df = true))
                push!(cells, use_refs ? ReportRef("$(ek).df2") : ReportFun._num_cell(r.DFd; is_df = true))
            end
            if show_ss
                push!(cells, use_refs ? ReportRef("$(ek).ssn") : ReportFun._num_cell(r.SSn; digits_kind = "stat"))
                push!(cells, use_refs ? ReportRef("$(ek).ssd") : ReportFun._num_cell(r.SSd; digits_kind = "stat"))
            end
            if show_mse
                push!(cells, use_refs ? ReportRef("$(ek).mse") : ReportFun._num_cell(r.MSE; digits_kind = "stat"))
            end
            push!(cells, use_refs ? ReportRef("$(ek).F") : ReportFun._num_cell(r.F; digits_kind = "stat"))
            if use_refs
                push!(cells, stars_mode === :attach ? ReportFun._ref_stars_cell("$(ek).p", ek) : ReportRef("$(ek).p"))
                stars_mode === :column && push!(cells, ReportRef("$(ek).stars"))
            else
                push!(cells, ReportFun._num_cell(r.p; is_p = true, attach_stars = (stars_mode === :attach)))
                stars_mode === :column && push!(cells, ReportFun._num_cell(r.p; is_stars = true))
            end
            if !isnothing(es_info)
                if use_refs
                    push!(cells, ReportRef("$(ek).es"))
                else
                    ev = (hasproperty(r, es_info.col) && !ismissing(getproperty(r, es_info.col))) ? Float64(getproperty(r, es_info.col)) : NaN
                    push!(cells, isnan(ev) ? nothing : ReportFun._num_cell(ev; digits_kind = "eta", bounded = true))
                end
            end
            if show_eps_col
                ev = (hasproperty(r, :ε) && !ismissing(r.ε)) ? Float64(r.ε) : NaN
                if isfinite(ev) && ev < 1.0 - 1e-9
                    push!(cells, use_refs ? ReportRef("$(ek).eps") : ReportFun._num_cell(ev; digits_kind = "stat", bounded = true))
                else
                    push!(cells, nothing)
                end
            end
            push!(rows, cells)
            push!(ind, is_grouped)
        end
    end

    resolved_note = if note === :auto
        sentences = Vector{Any}[]
        if !isnothing(es_info)
            push!(sentences, Any["Effect sizes are $(es_info.desc)", es_info.sym, "."])
        end
        if show_eps_col
            cname = epsilon_type === :GG ? "Greenhouse–Geisser " : (epsilon_type === :HF ? "Huynh–Feldt " : "")
            push!(sentences, Any["$(cname)sphericity corrections (", eps_sym, ") were applied where appropriate."])
        end
        if jackknife
            push!(sentences, Any["Jackknife-adjusted ", :Fc, " statistics are reported."])
        end
        stars_mode !== :none && push!(sentences, ReportFun._stars_note_parts(style))
        ReportFun._join_note_sentences(sentences)
    else
        note
    end

    return ReportTable(
        name, hdrs, rows;
        align = isnothing(align) ? al : align,
        indent_rows = ind,
        caption = caption, label = label, note = resolved_note,
        kwargs...,
    )
end

ReportFun.ReportTable(aov::AnovaFun.AnovaResult; kwargs...) = ReportTable("", aov; kwargs...)
function ReportFun.ReportTable(name::AbstractString, aov::AnovaFun.AnovaResult; kwargs...)
    return _build_anova_table(name, Pair{Union{String,Nothing},AnovaFun.AnovaResult}[nothing => aov]; kwargs...)
end

ReportFun.ReportTable(aovs::AbstractVector{<:Pair{<:AbstractString,<:AnovaFun.AnovaResult}}; kwargs...) =
    ReportTable("", aovs; kwargs...)
function ReportFun.ReportTable(
    name::AbstractString,
    aovs::AbstractVector{<:Pair{<:AbstractString,<:AnovaFun.AnovaResult}};
    kwargs...,
)
    groups = Pair{Union{String,Nothing},AnovaFun.AnovaResult}[String(first(p)) => last(p) for p in aovs]
    return _build_anova_table(name, groups; kwargs...)
end

# ── EmmeansResult: report! & ReportTable (single & multi-DV side-by-side) ───────────────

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
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
)
    if !isnothing(factor) || !isnothing(level)
        (isnothing(factor) || isnothing(level)) &&
            throw(ArgumentError("Provide both `factor` and `level` to select a single EmmeansResult cell"))
        f_s, l_s = string(factor), string(level)
        idx = findfirst(r -> string(r.Effect) == f_s && string(r.Level) == l_s, eachrow(em.means))
        isnothing(idx) && throw(ArgumentError("Factor '$f_s' level '$l_s' not found in EmmeansResult"))
        ReportFun._put_entry!(store, key, _emmeans_row_to_entry(em.means[idx, :], f_s, l_s, unit, signed, digits, display))
    else
        for r in eachrow(em.means)
            eff, lvl = string(r.Effect), string(r.Level)
            full_k = isempty(key) ? "$(ReportFun._slugify(eff)).$(ReportFun._slugify(lvl))" :
                                    "$(key).$(ReportFun._slugify(eff)).$(ReportFun._slugify(lvl))"
            ReportFun._put_entry!(store, full_k, _emmeans_row_to_entry(r, eff, lvl, unit, signed, digits, display))
        end
    end

    if table !== false
        tname = table === true ? (isempty(key) ? "emmeans" : String(key)) : String(table)
        t_dig = isnothing(digits) ? ReportFun.style_config(store.style).desc_digits : digits
        tbl = ReportTable(tname, em; digits = t_dig, unit = unit, signed = signed, style = store.style, table_kwargs...)
        ReportFun._put_table!(store, tbl)
    end
    return em
end

function _filter_emmeans_rows(em::AnovaFun.EmmeansResult; effect = nothing, include_grand_mean::Bool = false)
    if !isnothing(effect)
        target = _norm_effect(string(effect))
        rows = [r for r in eachrow(em.means) if _norm_effect(string(r.Effect)) == target]
        isempty(rows) && throw(ArgumentError("Effect '$(effect)' not found in EmmeansResult (available: $(unique(string.(em.means.Effect))))"))
        return rows
    end
    return [r for r in eachrow(em.means) if include_grand_mean || string(r.Effect) != "Grand Mean"]
end

function _emmeans_col_header(col::Symbol, style::ReportFun.AbstractReportStyle, level::Real)
    col === :N && return :N
    col === :M && return :M
    col === :SD && return :SD
    col === :SE && return :SE
    col === :CI && return ReportFun._ci_header_label(style; level = level)
    col === :Lower && return "Lower"
    col === :Upper && return "Upper"
    throw(ArgumentError("Unsupported EmmeansResult column :$col. Expected one of :N, :M, :SD, :SE, :CI, :Lower, :Upper."))
end

function _emmeans_col_cell(r, col::Symbol, digits::Int, signed::Bool)
    isnothing(r) && return nothing
    col === :N && return (hasproperty(r, :N) && !ismissing(r.N) ? Int(r.N) : nothing)
    col === :M && return ReportFun._num_cell(r.Mean; digits = digits, signed = signed)
    col === :SD && return (hasproperty(r, :SD) && !ismissing(r.SD) ? ReportFun._num_cell(r.SD; digits = digits) : nothing)
    col === :SE && return (hasproperty(r, :SE) && !ismissing(r.SE) ? ReportFun._num_cell(r.SE; digits = digits) : nothing)
    col === :CI && return (hasproperty(r, :Lower) && hasproperty(r, :Upper) && !ismissing(r.Lower) && !ismissing(r.Upper) ?
                           ReportFun._ci_cell(r.Lower, r.Upper; digits = digits, signed = signed) : nothing)
    col === :Lower && return (hasproperty(r, :Lower) && !ismissing(r.Lower) ? ReportFun._num_cell(r.Lower; digits = digits, signed = signed) : nothing)
    col === :Upper && return (hasproperty(r, :Upper) && !ismissing(r.Upper) ? ReportFun._num_cell(r.Upper; digits = digits, signed = signed) : nothing)
    throw(ArgumentError("Unsupported EmmeansResult column :$col"))
end

function _emmeans_formatted_cell(r, format::Symbol, digits::Int, signed::Bool)
    isnothing(r) && return nothing
    format === :m_only && return ReportFun._num_cell(r.Mean; digits = digits, signed = signed)
    format === :m_sd && return ReportFun._stat_pair_cell(r.Mean, hasproperty(r, :SD) ? r.SD : NaN; digits = digits, signed = signed)
    format === :m_se && return ReportFun._stat_pair_cell(r.Mean, hasproperty(r, :SE) ? r.SE : NaN; digits = digits, signed = signed)
    format === :m_ci && return ReportFun._m_ci_cell(
        r.Mean,
        hasproperty(r, :Lower) ? r.Lower : NaN,
        hasproperty(r, :Upper) ? r.Upper : NaN;
        digits = digits, signed = signed,
    )
    throw(ArgumentError("Unsupported EmmeansResult format :$format. Expected :columns, :m_sd, :m_se, :m_ci, or :m_only."))
end

function _emmeans_format_label(format::Symbol, style::ReportFun.AbstractReportStyle, level::Real, unit::AbstractString = "")
    us = isempty(unit) ? "" : " [$(unit)]"
    format === :m_only && return isempty(unit) ? :M : (:M, us)
    format === :m_sd && return isempty(unit) ? (:M, " (", :SD, ")") : (:M, " (", :SD, ")", us)
    format === :m_se && return isempty(unit) ? (:M, " (", :SE, ")") : (:M, " (", :SE, ")", us)
    if format === :m_ci
        ci_lbl = ReportFun._ci_header_label(style; level = level)
        return isempty(unit) ? (:M, " [$(ci_lbl)]") : (:M, " [$(ci_lbl)]", us)
    end
    throw(ArgumentError("Unsupported EmmeansResult format :$format"))
end

function _emmeans_skeleton(rows, split_levels::Bool)
    effs = unique(String[string(r.Effect) for r in rows])
    if length(effs) == 1 && split_levels && effs[1] != "Grand Mean"
        fnames = String[String(strip(s)) for s in split(effs[1], " × ")]
        splits = [String[String(strip(p)) for p in split(string(r.Level), ",")] for r in rows]
        if all(sp -> length(sp) == length(fnames), splits)
            return (grouped = false, lead_headers = Any[fnames...], row_specs = [(string(r.Effect), string(r.Level), sp) for (r, sp) in zip(rows, splits)])
        end
    end
    if length(effs) == 1
        return (grouped = false, lead_headers = Any["Level"], row_specs = [(string(r.Effect), string(r.Level), Any[string(r.Level)]) for r in rows])
    end
    return (grouped = true, lead_headers = Any["Level"], row_specs = [(string(r.Effect), string(r.Level), Any[string(r.Level)]) for r in rows])
end

ReportFun.ReportTable(em::AnovaFun.EmmeansResult; kwargs...) = ReportTable("", em; kwargs...)

function ReportFun.ReportTable(
    name::AbstractString,
    em::AnovaFun.EmmeansResult;
    effect::Union{AbstractString,Symbol,Nothing} = nothing,
    include_grand_mean::Bool = false,
    split_levels::Bool = true,
    format::Symbol = :columns,
    columns::AbstractVector{Symbol} = [:M, :SD],
    digits::Int = 2,
    unit::AbstractString = "",
    signed::Bool = false,
    caption = "",
    label::AbstractString = "",
    note = "",
    style::ReportFun.AbstractReportStyle = APA7(),
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    kwargs...,
)
    frows = _filter_emmeans_rows(em; effect = effect, include_grand_mean = include_grand_mean)
    isempty(frows) && throw(ArgumentError("No rows in EmmeansResult to build ReportTable"))
    skel = _emmeans_skeleton(frows, split_levels)

    val_hdrs = if format === :columns
        Any[_emmeans_col_header(c, style, em.level) for c in columns]
    else
        Any[_emmeans_format_label(format, style, em.level, unit)]
    end
    hdrs = vcat(skel.lead_headers, val_hdrs)
    al = vcat(fill(:l, length(skel.lead_headers)), fill(:r, length(val_hdrs)))

    rows = Any[]
    ind = Bool[]
    last_eff = ""
    for (r, (eff, _, lead)) in zip(frows, skel.row_specs)
        if skel.grouped && eff != last_eff
            push!(rows, TableGroupRow(eff))
            push!(ind, false)
            last_eff = eff
        end
        vcells = if format === :columns
            Any[_emmeans_col_cell(r, c, digits, signed) for c in columns]
        else
            Any[_emmeans_formatted_cell(r, format, digits, signed)]
        end
        push!(rows, vcat(Any[lead...], vcells))
        push!(ind, skel.grouped)
    end

    return ReportTable(
        name, hdrs, rows;
        align = isnothing(align) ? al : align,
        indent_rows = ind,
        caption = caption, label = label, note = note,
        kwargs...,
    )
end

function _build_multi_emmeans_table(
    name::AbstractString,
    labeled_ems::Vector{Pair{String,AnovaFun.EmmeansResult}};
    effect::Union{AbstractString,Symbol,Nothing} = nothing,
    include_grand_mean::Bool = false,
    split_levels::Bool = true,
    format::Symbol = :m_sd,
    columns::AbstractVector{Symbol} = [:M, :SD],
    digits::Union{Int,AbstractVector{Int}} = 2,
    signed::Union{Bool,AbstractVector{Bool}} = false,
    caption = "",
    label::AbstractString = "",
    note = "",
    style::ReportFun.AbstractReportStyle = APA7(),
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    kwargs...,
)::ReportTable
    isempty(labeled_ems) && throw(ArgumentError("Multi-DV EmmeansResult ReportTable requires at least one EmmeansResult"))
    ndv = length(labeled_ems)
    digs = digits isa Integer ? fill(Int(digits), ndv) : collect(Int, digits)
    sgns = signed isa Bool ? fill(signed, ndv) : collect(Bool, signed)
    length(digs) == ndv || throw(ArgumentError("`digits` length ($(length(digs))) must be 1 or match number of EmmeansResults ($ndv)"))
    length(sgns) == ndv || throw(ArgumentError("`signed` length ($(length(sgns))) must be 1 or match number of EmmeansResults ($ndv)"))

    first_em = last(labeled_ems[1])
    frows = _filter_emmeans_rows(first_em; effect = effect, include_grand_mean = include_grand_mean)
    isempty(frows) && throw(ArgumentError("No rows in EmmeansResult to build ReportTable"))
    skel = _emmeans_skeleton(frows, split_levels)

    # Index each DV's rows by (Effect, Level)
    lookups = [
        Dict{Tuple{String,String},Any}(
            (string(r.Effect), string(r.Level)) => r
            for r in _filter_emmeans_rows(em; effect = effect, include_grand_mean = include_grand_mean)
        )
        for (_, em) in labeled_ems
    ]

    nlead = length(skel.lead_headers)
    hdrs = Any[skel.lead_headers...]
    subh = format === :columns ? nothing : Any[fill("", nlead)...]
    spans = Pair{Any,UnitRange{Int}}[]
    for (dv_lbl, em) in labeled_ems
        if format === :columns
            start_c = length(hdrs) + 1
            for c in columns
                push!(hdrs, _emmeans_col_header(c, style, em.level))
            end
            push!(spans, dv_lbl => (start_c:length(hdrs)))
        else
            push!(hdrs, dv_lbl)
            push!(subh, _emmeans_format_label(format, style, em.level))
        end
    end
    al = vcat(fill(:l, nlead), fill(:r, length(hdrs) - nlead))

    rows = Any[]
    ind = Bool[]
    last_eff = ""
    for (eff, lvl, lead) in skel.row_specs
        if skel.grouped && eff != last_eff
            push!(rows, TableGroupRow(eff))
            push!(ind, false)
            last_eff = eff
        end
        cells = Any[lead...]
        for i in 1:ndv
            r = get(lookups[i], (eff, lvl), nothing)
            if format === :columns
                for c in columns
                    push!(cells, _emmeans_col_cell(r, c, digs[i], sgns[i]))
                end
            else
                push!(cells, _emmeans_formatted_cell(r, format, digs[i], sgns[i]))
            end
        end
        push!(rows, cells)
        push!(ind, skel.grouped)
    end

    return ReportTable(
        name, hdrs, rows;
        subheaders = subh,
        spanners = isempty(spans) ? nothing : spans,
        align = isnothing(align) ? al : align,
        indent_rows = ind,
        caption = caption, label = label, note = note,
        kwargs...,
    )
end

ReportFun.ReportTable(ems::AbstractVector{<:Pair{<:AbstractString,<:AnovaFun.EmmeansResult}}; kwargs...) =
    ReportTable("", ems; kwargs...)
function ReportFun.ReportTable(
    name::AbstractString,
    ems::AbstractVector{<:Pair{<:AbstractString,<:AnovaFun.EmmeansResult}};
    kwargs...,
)
    return _build_multi_emmeans_table(name, Pair{String,AnovaFun.EmmeansResult}[String(first(p)) => last(p) for p in ems]; kwargs...)
end

ReportFun.ReportTable(ems::AbstractVector{<:AnovaFun.EmmeansResult}; kwargs...) = ReportTable("", ems; kwargs...)
function ReportFun.ReportTable(
    name::AbstractString,
    ems::AbstractVector{<:AnovaFun.EmmeansResult};
    dv_labels::Union{AbstractVector{<:AbstractString},Nothing} = nothing,
    kwargs...,
)
    lbls = isnothing(dv_labels) ? [string(em.anova.dv) for em in ems] : String[String(l) for l in dv_labels]
    length(lbls) == length(ems) || throw(ArgumentError("`dv_labels` length must match number of EmmeansResults"))
    return _build_multi_emmeans_table(name, Pair{String,AnovaFun.EmmeansResult}[lbls[i] => ems[i] for i in eachindex(ems)]; kwargs...)
end

# ── PairwiseResult: report! & ReportTable ───────────────────────────────────────────────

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
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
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
    else
        suffixes = _pairwise_suffixes(pw.table)
        for (r, suffix) in zip(eachrow(pw.table), suffixes)
            full_k = isempty(key) ? suffix : "$(key).$(suffix)"
            ReportFun._put_entry!(store, full_k, _pairwise_row_to_entry(r, adjusted, unit, signed, digits))
        end
    end

    if table !== false
        tname = table === true ? (isempty(key) ? "pairwise" : String(key)) : String(table)
        t_dig = isnothing(digits) ? ReportFun.style_config(store.style).desc_digits : digits
        tbl = ReportTable(tname, pw; adjusted = adjusted, digits = t_dig, unit = unit, signed = signed, style = store.style, table_kwargs...)
        ReportFun._put_table!(store, tbl)
    end
    return pw
end

ReportFun.ReportTable(pw::AnovaFun.PairwiseResult; kwargs...) = ReportTable("", pw; kwargs...)

function ReportFun.ReportTable(
    name::AbstractString,
    pw::AnovaFun.PairwiseResult;
    adjusted::Bool = true,
    include_se::Bool = true,
    include_ci::Bool = true,
    include_stars::Union{Bool,Symbol} = false,
    digits::Int = 2,
    unit::AbstractString = "",
    signed::Bool = false,
    caption = "",
    label::AbstractString = "",
    note = :auto,
    style::ReportFun.AbstractReportStyle = APA7(),
    align::Union{AbstractVector{Symbol},Nothing} = nothing,
    kwargs...,
)
    tbl = pw.table
    size(tbl, 1) > 0 || throw(ArgumentError("Cannot build ReportTable from an empty PairwiseResult"))
    stars_mode = ReportFun._check_stars_mode(include_stars)

    has_padj = adjusted && hasproperty(tbl, :p_adj) && any(r -> !ismissing(r.p_adj) && Float64(r.p_adj) != Float64(r.p), eachrow(tbl))
    has_ci = include_ci && hasproperty(tbl, :Lower) && hasproperty(tbl, :Upper)
    ctxs = [_row_context(r) for r in eachrow(tbl)]
    nonempty_ctxs = unique(filter(!isempty, ctxs))
    use_groups = length(nonempty_ctxs) > 1

    est_hdr = isempty(unit) ? "Estimate" : "Estimate ($(unit))"
    hdrs = Any["Contrast", est_hdr]
    al = Symbol[:l, :r]
    if include_se
        push!(hdrs, :SE); push!(al, :r)
    end
    push!(hdrs, :df, :t, has_padj ? :p_adj : :p)
    append!(al, (:r, :r, :r))
    if stars_mode === :column
        push!(hdrs, ""); push!(al, :l)
    end
    if has_ci
        push!(hdrs, ReportFun._ci_header_label(style)); push!(al, :r)
    end

    rows = Any[]
    ind = Bool[]
    last_ctx = nothing
    for (i, r) in enumerate(eachrow(tbl))
        if use_groups && ctxs[i] != last_ctx
            push!(rows, TableGroupRow(ctxs[i]))
            push!(ind, false)
            last_ctx = ctxs[i]
        end
        p_v = (adjusted && hasproperty(r, :p_adj) && !ismissing(r.p_adj)) ? Float64(r.p_adj) : Float64(r.p)
        cells = Any[
            string(r.Contrast),
            ReportFun._num_cell(r.Estimate; digits = digits, signed = signed),
        ]
        include_se && push!(cells, ReportFun._num_cell(r.SE; digits = digits))
        push!(cells, ReportFun._num_cell(r.df; is_df = true))
        push!(cells, ReportFun._num_cell(r.t; digits_kind = "stat"))
        push!(cells, ReportFun._num_cell(p_v; is_p = true, attach_stars = (stars_mode === :attach)))
        stars_mode === :column && push!(cells, ReportFun._num_cell(p_v; is_stars = true))
        if has_ci
            push!(cells, (ismissing(r.Lower) || ismissing(r.Upper)) ? nothing :
                         ReportFun._ci_cell(r.Lower, r.Upper; digits = digits, signed = signed))
        end
        push!(rows, cells)
        push!(ind, use_groups)
    end

    resolved_note = if note === :auto
        sentences = Vector{Any}[]
        has_padj && push!(sentences, Any[:p_adj, " values are adjusted for multiple comparisons."])
        stars_mode !== :none && push!(sentences, ReportFun._stars_note_parts(style))
        ReportFun._join_note_sentences(sentences)
    else
        note
    end

    return ReportTable(
        name, hdrs, rows;
        align = isnothing(align) ? al : align,
        indent_rows = ind,
        caption = caption, label = label, note = resolved_note,
        kwargs...,
    )
end

end # module ReportFunAnovaFunExt
