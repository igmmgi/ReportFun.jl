# Unified recording API (`report!`, `report`, `@report`), implicit store, and `ReportFun.toml` discovery.
#
# Rule: ReportFun never performs statistical inference — it does not compute test statistics,
# p-values, standard errors, or confidence intervals. It only applies simple display
# transformations to reported quantities (percentages from counts, reciprocal Bayes factors,
# odds ratios as exp(b) of a reported log-odds estimate and its reported CI, unit scaling).

# ── Active session, ReportFun.toml auto-discovery, and lifecycle ────────────────────────

mutable struct _ReportSession
    store::ReportStore
    latex::Union{String,Nothing}
    tables_dir::Union{String,Nothing}
    typst::Union{String,Nothing}
    quarto::Union{String,Nothing}
    default_prefix::String
    autosave::Bool
    dirty::Bool
end

const _STATE_LOCK = ReentrantLock()
const _EXPLICIT_SESSION = Ref{Union{_ReportSession,Nothing}}(nothing)
const _TOML_SESSIONS = Dict{Tuple{String,Union{String,Nothing}},_ReportSession}()
const _FALLBACK_SESSION = Ref{Union{_ReportSession,Nothing}}(nothing)
const _PREFIX = Ref{String}("")
const _BATCH_DEPTH = Ref{Int}(0)
const _ATEXIT_REGISTERED = Ref{Bool}(false)

function _ensure_atexit!()
    _ATEXIT_REGISTERED[] && return
    _ATEXIT_REGISTERED[] = true
    atexit(report_flush)
end

function _find_toml(start_dir::AbstractString)::Union{String,Nothing}
    dir = abspath(String(start_dir))
    while true
        candidate = joinpath(dir, "ReportFun.toml")
        isfile(candidate) && return candidate
        parent = dirname(dir)
        parent == dir && return nothing
        dir = parent
    end
end

function _resolve_rel(base_dir::String, val)::Union{String,Nothing}
    (isnothing(val) || isempty(strip(string(val)))) && return nothing
    p = String(val)
    return isabspath(p) ? p : abspath(joinpath(base_dir, p))
end

function _open_toml_session(toml_path::String, caller_source::Union{String,Nothing})::_ReportSession
    cfg = TOML.parsefile(toml_path)
    base_dir = dirname(toml_path)
    store_path = _resolve_rel(base_dir, get(cfg, "store", "stats.json"))
    style = _style_from_name(string(get(cfg, "style", "APA7")), get(cfg, "style_options", Dict{String,Any}()))
    replace_source = Bool(get(cfg, "replace_source", !isinteractive()))
    warn_overwrite = Bool(get(cfg, "warn_overwrite", true))
    autosave = Bool(get(cfg, "autosave", true))
    latex = _resolve_rel(base_dir, get(cfg, "latex", nothing))
    tables_dir = _resolve_rel(base_dir, get(cfg, "tables_dir", nothing))
    typst = _resolve_rel(base_dir, get(cfg, "typst", nothing))
    quarto = _resolve_rel(base_dir, get(cfg, "quarto", nothing))
    default_prefix = String(strip(string(get(cfg, "prefix", "")), '.'))
    store = ReportStore(store_path; source = caller_source, style = style, replace_source = replace_source, warn_overwrite = warn_overwrite)
    _ensure_atexit!()
    return _ReportSession(store, latex, tables_dir, typst, quarto, default_prefix, autosave, false)
end

function _active_session()::_ReportSession
    lock(_STATE_LOCK) do
        isnothing(_EXPLICIT_SESSION[]) || return _EXPLICIT_SESSION[]
        caller_file = _infer_caller_file()
        start_dir = isnothing(caller_file) ? pwd() : dirname(caller_file)
        toml_path = _find_toml(start_dir)
        if !isnothing(toml_path)
            caller_src = isnothing(caller_file) ? nothing : splitext(basename(caller_file))[1]
            return get!(_TOML_SESSIONS, (toml_path, caller_src)) do
                _open_toml_session(toml_path, caller_src)
            end
        end
        if isnothing(_FALLBACK_SESSION[])
            _FALLBACK_SESSION[] = _ReportSession(
                ReportStore(nothing; source = nothing, replace_source = false),
                nothing, nothing, nothing, nothing, "", false, false,
            )
        end
        return _FALLBACK_SESSION[]
    end
end

_needs_prune(sess::_ReportSession)::Bool =
    sess.store.replace_source && !isempty(sess.store.dropped) && !isempty(sess.store.recorded)

function _flush_session!(sess::_ReportSession; force::Bool = false, prune::Bool = true)
    isnothing(sess.store.path) && (sess.dirty = false; return sess.store)
    _, changed = _save_with_changed!(sess.store; prune = prune)
    sess.dirty = false
    if !isnothing(sess.latex) && (changed || force || !isfile(sess.latex))
        export_latex(sess.store, sess.latex; tables_dir = sess.tables_dir)
    end
    isnothing(sess.typst) || export_typst(sess.store, sess.typst; _save = false)
    isnothing(sess.quarto) || export_quarto(sess.store, sess.quarto; _save = false)
    return sess.store
end

function _after_record!(sess::_ReportSession)
    sess.dirty = true
    # Defer replace_source stale-key pruning until report_flush() / atexit so earlier report!
    # calls never drop not-yet-reached keys of this source (or break cross-script tables mid-run).
    (sess.autosave && _BATCH_DEPTH[] == 0) && _flush_session!(sess; prune = false)
    return nothing
end

function _apply_prefix(sess::_ReportSession, key::AbstractString)::String
    pre = isempty(_PREFIX[]) ? sess.default_prefix : _PREFIX[]
    k = String(key)
    isempty(pre) && return k
    isempty(k) && return pre
    return "$(pre).$(k)"
end

"""
    report_to(path::AbstractString; style = APA7(), source = :auto,
              replace_source = !isinteractive(), latex = nothing, tables_dir = nothing,
              typst = nothing, quarto = nothing, prefix = nothing, autosave = true) -> ReportStore
    report_to()

Configure where [`report!`](@ref) writes results and optional manuscript exports (`latex`,
`tables_dir`, `typst`, `quarto`). Overrides any `ReportFun.toml` in parent directories.

Call `report_to()` with no arguments to clear the explicit target and revert to `ReportFun.toml`
auto-discovery (or the default in-memory store).
"""
function report_to(
    path::AbstractString;
    style::AbstractReportStyle = APA7(),
    source::Union{AbstractString,Symbol,Nothing} = :auto,
    replace_source::Bool = !isinteractive(),
    warn_overwrite::Bool = true,
    latex::Union{AbstractString,Nothing} = nothing,
    tables_dir::Union{AbstractString,Nothing} = nothing,
    typst::Union{AbstractString,Nothing} = nothing,
    quarto::Union{AbstractString,Nothing} = nothing,
    prefix::Union{AbstractString,Nothing} = nothing,
    autosave::Bool = true,
)::ReportStore
    prev = lock(() -> _EXPLICIT_SESSION[], _STATE_LOCK)
    (!isnothing(prev) && (prev.dirty || _needs_prune(prev))) && _flush_session!(prev; prune = true)
    store = ReportStore(path; source = _resolve_source(source), style = style, replace_source = replace_source, warn_overwrite = warn_overwrite)
    sess = _ReportSession(
        store,
        isnothing(latex) ? nothing : abspath(String(latex)),
        isnothing(tables_dir) ? nothing : abspath(String(tables_dir)),
        isnothing(typst) ? nothing : abspath(String(typst)),
        isnothing(quarto) ? nothing : abspath(String(quarto)),
        "",
        autosave,
        false,
    )
    lock(_STATE_LOCK) do
        _EXPLICIT_SESSION[] = sess
        isnothing(prefix) || (_PREFIX[] = String(strip(String(prefix), '.')))
        _ensure_atexit!()
    end
    return store
end

function report_to(::Nothing = nothing)
    prev = lock(_STATE_LOCK) do
        old = _EXPLICIT_SESSION[]
        _EXPLICIT_SESSION[] = nothing
        old
    end
    (!isnothing(prev) && (prev.dirty || _needs_prune(prev))) && _flush_session!(prev; prune = true)
    return nothing
end

"""
    report_prefix(prefix::AbstractString = "") -> String
    report_prefix(f::Function, prefix::AbstractString)

Prepend `prefix` to all keys recorded with [`report!`](@ref) (e.g. `report_prefix("exp1")` turns
`"cond"` into `"exp1.cond"`). Call `report_prefix()` to clear, or pass a `do` block to scope
the prefix temporarily.
"""
function report_prefix(prefix::AbstractString = "")::String
    p = String(strip(String(prefix), '.'))
    lock(() -> (_PREFIX[] = p), _STATE_LOCK)
    return p
end

function report_prefix(f::Function, prefix::AbstractString)
    prev = lock(() -> _PREFIX[], _STATE_LOCK)
    report_prefix(prefix)
    try
        return f()
    finally
        report_prefix(prev)
    end
end

"""
    report_flush(; force::Bool = false, prune::Bool = true)

Save any active or auto-discovered stores and refresh their configured exports (`stats.tex`,
`rep.typ`, Quarto). Runs automatically at process exit via `atexit`, and when switching targets
with [`report_to`](@ref).

Each [`report!`](@ref) call also autosaves (when `autosave = true`, the default), but those
intermediate saves never prune. Stale keys from a previous run of the same script
(`replace_source = true`) are only removed here, once the script has finished recording, so a
cross-script table never loses a key that the current run simply has not reached yet.

- `force = true` rewrites the exports even if nothing changed.
- `prune = false` saves without removing stale keys.
"""
function report_flush(; force::Bool = false, prune::Bool = true)
    sessions = lock(_STATE_LOCK) do
        s = _ReportSession[]
        isnothing(_EXPLICIT_SESSION[]) || push!(s, _EXPLICIT_SESSION[])
        append!(s, values(_TOML_SESSIONS))
        s
    end
    for sess in sessions
        (sess.dirty || force || (prune && _needs_prune(sess))) && _flush_session!(sess; force = force, prune = prune)
    end
    return nothing
end

"""
    report_batch(f::Function)

Pause per-call autosaving while `f()` runs, then flush once at the end. Useful when recording
hundreds of keys inside a loop.
"""
function report_batch(f::Function)
    lock(() -> (_BATCH_DEPTH[] += 1), _STATE_LOCK)
    try
        return f()
    finally
        should_flush = lock(_STATE_LOCK) do
            _BATCH_DEPTH[] = max(0, _BATCH_DEPTH[] - 1)
            _BATCH_DEPTH[] == 0
        end
        should_flush && report_flush(; prune = false)
    end
end

"""
    ReportFun.reset_session!()

Clear active targets, cached `ReportFun.toml` sessions, prefixes, and session-written key tracking.
Useful in tests or when re-running scripts from scratch in a long-running REPL.
"""
function reset_session!()
    lock(() -> empty!(_SESSION_WRITTEN), _SESSION_LOCK)
    lock(_STATE_LOCK) do
        _EXPLICIT_SESSION[] = nothing
        empty!(_TOML_SESSIONS)
        _FALLBACK_SESSION[] = nothing
        _PREFIX[] = ""
        _BATCH_DEPTH[] = 0
    end
    return nothing
end

# ── Internal entry builders & shared extension helpers ──────────────────────────────────

function _meta(; kwargs...)
    m = OrderedDict{String,Any}()
    for (k, v) in kwargs
        isnothing(v) || (m[string(k)] = v isa Symbol ? string(v) : v)
    end
    return m
end

function _raw(; kwargs...)
    r = OrderedDict{String,Any}()
    for (k, v) in kwargs
        isnothing(v) && continue
        r[string(k)] = v isa Integer && !(v isa Bool) ? Int(v) : (v isa Real ? Float64(v) : v)
    end
    return r
end

_ci_raw!(raw, ci) = isnothing(ci) || (raw["ci_low"] = Float64(ci[1]); raw["ci_high"] = Float64(ci[2]))

function _field(nt::NamedTuple, names::Symbol...)
    for n in names
        (hasproperty(nt, n) && !isnothing(getproperty(nt, n))) && return getproperty(nt, n)
    end
    return nothing
end

function _resolve_coef(rownms::Vector{String}, coef)::Int
    if coef isa Integer
        (1 <= coef <= length(rownms)) || throw(BoundsError(rownms, coef))
        return Int(coef)
    end
    target = String(coef)
    idx = findfirst(==(target), rownms)
    isnothing(idx) || return idx
    matches = findall(r -> startswith(r, target * ":"), rownms)
    length(matches) == 1 && return matches[1]
    throw(ArgumentError("Coefficient '$target' not uniquely found in model terms $(rownms)"))
end

function _record_model_terms!(
    store::ReportStore,
    key::AbstractString,
    terms::Vector{Pair{String,OrderedDict{String,Any}}};
    term = nothing,
    include_intercept::Bool = false,
    coef_map::Union{AbstractDict,Nothing} = nothing,
    show_or::Bool = false,
    show_exp::Bool = false,
    show_ci::Bool = false,
    standardized::Bool = false,
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
)
    mk(raw, nm) = ReportEntry(:regression, raw; meta = _meta(;
        term = nm, show_or, show_exp = show_exp ? true : nothing,
        show_ci = show_ci ? true : nothing, standardized = standardized ? true : nothing,
        unit = String(unit), signed, digits,
    ))
    if !isnothing(term)
        nm, raw = terms[_resolve_coef(first.(terms), term)]
        _put_entry!(store, key, mk(raw, nm))
        return nothing
    end
    for (nm, raw) in terms
        (!include_intercept && nm == "(Intercept)") && continue
        suffix = (!isnothing(coef_map) && haskey(coef_map, nm)) ? String(coef_map[nm]) : _slugify(nm)
        k = isempty(key) ? suffix : "$(key).$(suffix)"
        _put_entry!(store, k, mk(raw, nm))
    end
    return nothing
end

function _record_scalar!(
    store::ReportStore,
    key::AbstractString,
    value::Union{Real,AbstractString};
    digits::Union{Integer,Nothing} = nothing,
    bounded::Bool = false,
    signed::Bool = false,
    unit::AbstractString = "",
    is_int::Bool = value isa Integer,
    is_p::Bool = false,
    p_label::Union{Symbol,Nothing} = nothing,
    raw::Bool = false,
)
    v = value isa AbstractString ? String(value) : (is_int ? round(Int, value) : Float64(value))
    lbl = (is_p && !isnothing(p_label) && p_label !== :p) ? string(p_label) : nothing
    return _put_entry!(store, key, ReportEntry(:scalar, OrderedDict{String,Any}("value" => v);
                                               meta = _meta(; digits, bounded, signed, unit = String(unit), is_int, is_p, p_label = lbl, raw)))
end

function _record_range!(
    store::ReportStore,
    key::AbstractString;
    range = nothing,
    low::Union{Real,Nothing} = nothing,
    high::Union{Real,Nothing} = nothing,
    digits::Union{Integer,Nothing} = nothing,
    bounded::Bool = false,
    signed::Bool = false,
    unit::AbstractString = "",
    is_int::Union{Bool,Nothing} = nothing,
)
    lo, hi = if !isnothing(range)
        length(range) == 2 || throw(ArgumentError("`range` must have 2 elements (low, high) (key '$key')"))
        (range[1], range[2])
    elseif !isnothing(low) && !isnothing(high)
        (low, high)
    else
        throw(ArgumentError("Range report (key '$key') requires `range = (low, high)` or `low` and `high`"))
    end
    int_flag = isnothing(is_int) ? (lo isa Integer && hi isa Integer) : is_int
    raw = _raw(; low = Float64(lo), high = Float64(hi))
    return _put_entry!(store, key, ReportEntry(:range, raw; meta = _meta(; digits, bounded, signed, unit = String(unit), is_int = int_flag)))
end

function _record_proportion!(
    store::ReportStore,
    key::AbstractString;
    count::Integer,
    total::Integer,
    pct::Union{Real,Nothing} = nothing,
    p::Union{Real,Nothing} = nothing,
    digits::Integer = 1,
)
    return _put_entry!(store, key, ReportEntry(:proportion, _raw(; count, total, pct, p); meta = _meta(; digits)))
end

function _record_descriptives!(
    store::ReportStore,
    key::AbstractString;
    mean::Union{Real,Nothing} = nothing,
    sd::Union{Real,Nothing} = nothing,
    sem::Union{Real,Nothing} = nothing,
    median::Union{Real,Nothing} = nothing,
    iqr::Union{Real,Nothing} = nothing,
    quartiles::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    q1::Union{Real,Nothing} = nothing,
    q3::Union{Real,Nothing} = nothing,
    min::Union{Real,Nothing} = nothing,
    max::Union{Real,Nothing} = nothing,
    ci::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    n::Union{Integer,Nothing} = nothing,
    scale::Real = 1.0,
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
    display::Symbol = :auto,
)
    (isnothing(mean) && isnothing(median)) &&
        throw(ArgumentError("Descriptive report (key '$key') requires `mean` or `median`"))
    if !isnothing(quartiles)
        length(quartiles) == 2 || throw(ArgumentError("`quartiles` must have 2 elements (q1, q3) (key '$key')"))
        q1, q3 = something(q1, quartiles[1]), something(q3, quartiles[2])
    end
    raw = _raw(; n, mean, sd, sem, median, iqr, q1, q3, min, max)
    _ci_raw!(raw, ci)
    return _put_entry!(store, key, ReportEntry(:descriptive, raw; meta = _meta(; scale = Float64(scale), unit = String(unit), signed, digits, display)))
end

function _record_anova!(
    store::ReportStore,
    key::AbstractString;
    F::Union{Real,Nothing} = nothing,
    Fc::Union{Real,Nothing} = nothing,
    p::Real,
    df = nothing,
    df1::Union{Real,Nothing} = nothing,
    df2::Union{Real,Nothing} = nothing,
    etap2::Union{Real,Nothing} = nothing,
    etag2::Union{Real,Nothing} = nothing,
    eta2::Union{Real,Nothing} = nothing,
    omega2::Union{Real,Nothing} = nothing,
    es_ci::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    es_ci_level::Union{Real,Nothing} = nothing,
    epsilon::Union{Real,Nothing} = nothing,
    eps_gg::Union{Real,Nothing} = nothing,
    eps_hf::Union{Real,Nothing} = nothing,
    epsilon_type::Symbol = :generic,
    show_eps::Symbol = :auto,
    mauchly_w::Union{Real,Nothing} = nothing,
    mauchly_p::Union{Real,Nothing} = nothing,
    mse::Union{Real,Nothing} = nothing,
    ssn::Union{Real,Nothing} = nothing,
    ssd::Union{Real,Nothing} = nothing,
    n::Union{Integer,Nothing} = nothing,
    jackknife::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
)
    xor(isnothing(F), isnothing(Fc)) ||
        throw(ArgumentError("ANOVA report (key '$key') requires exactly one of `F` or `Fc`"))
    f_val = Float64(something(F, Fc))
    jk = jackknife || !isnothing(Fc)

    d1, d2 = if !isnothing(df)
        length(df) == 2 || throw(ArgumentError("ANOVA `df` must have 2 elements (df1, df2) (key '$key')"))
        (df[1], df[2])
    elseif !isnothing(df1) && !isnothing(df2)
        (df1, df2)
    else
        throw(ArgumentError("ANOVA report (key '$key') requires `df = (df1, df2)` or `df1` and `df2`"))
    end

    eps_provided = count(!isnothing, (epsilon, eps_gg, eps_hf))
    eps_provided <= 1 || throw(ArgumentError("Provide at most one of `epsilon`, `eps_gg`, or `eps_hf` (key '$key')"))
    eps_val, eps_t = if !isnothing(eps_gg)
        (eps_gg, :GG)
    elseif !isnothing(eps_hf)
        (eps_hf, :HF)
    else
        (epsilon, epsilon_type)
    end
    eps_t in (:generic, :GG, :HF) ||
        throw(ArgumentError("`epsilon_type` must be :generic, :GG, or :HF, got :$eps_t"))
    show_eps in (:auto, :always, :never) ||
        throw(ArgumentError("`show_eps` must be :auto, :always, or :never, got :$show_eps"))

    raw = _raw(;
        dfn = Float64(d1), dfd = Float64(d2), F = f_val, p = Float64(p),
        etap2, etag2, eta2, omega2, epsilon = eps_val,
        mauchly_w, mauchly_p, mse, ssn, ssd, n_id = n,
    )
    if !isnothing(es_ci)
        length(es_ci) == 2 || throw(ArgumentError("`es_ci` must have 2 elements (low, high) (key '$key')"))
        raw["es_ci_low"] = Float64(es_ci[1])
        raw["es_ci_high"] = Float64(es_ci[2])
    end
    meta = _meta(;
        digits,
        jackknife = jk ? true : nothing,
        epsilon_type = eps_t === :generic ? nothing : eps_t,
        show_eps = show_eps === :auto ? nothing : show_eps,
        es_ci_level = isnothing(es_ci_level) ? nothing : Float64(es_ci_level),
    )
    return _put_entry!(store, key, ReportEntry(:anova, raw; meta = meta))
end

function _record_mauchly!(
    store::ReportStore,
    key::AbstractString;
    mauchly_w::Real,
    p::Real,
    digits::Union{Integer,Nothing} = nothing,
)
    return _put_entry!(store, key, ReportEntry(:mauchly, _raw(; W = Float64(mauchly_w), p = Float64(p)); meta = _meta(; digits)))
end

function _record_ttest!(
    store::ReportStore,
    key::AbstractString;
    t::Real,
    df::Real,
    p::Real,
    dz::Union{Real,Nothing} = nothing,
    d::Union{Real,Nothing} = nothing,
    g::Union{Real,Nothing} = nothing,
    es_ci::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    es_ci_level::Union{Real,Nothing} = nothing,
    diff::Union{Real,Nothing} = nothing,
    se::Union{Real,Nothing} = nothing,
    ci::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    show_ci::Bool = false,
    means::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    m1::Union{Real,Nothing} = nothing,
    m2::Union{Real,Nothing} = nothing,
    sds::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    sd1::Union{Real,Nothing} = nothing,
    sd2::Union{Real,Nothing} = nothing,
    means_sep::AbstractString = " vs. ",
    bf01::Union{Real,Nothing} = nothing,
    bf10::Union{Real,Nothing} = nothing,
    show_bf::Bool = false,
    orientation::Symbol = :bf01,
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
)
    if !isnothing(means)
        length(means) == 2 || throw(ArgumentError("`means` must have 2 elements (m1, m2) (key '$key')"))
        m1, m2 = something(m1, means[1]), something(m2, means[2])
    end
    if !isnothing(sds)
        length(sds) == 2 || throw(ArgumentError("`sds` must have 2 elements (sd1, sd2) (key '$key')"))
        sd1, sd2 = something(sd1, sds[1]), something(sd2, sds[2])
    end
    raw = _raw(; df = Float64(df), t = Float64(t), p = Float64(p), dz, d, g, diff, se, m1, m2, sd1, sd2, bf01, bf10)
    _ci_raw!(raw, ci)
    if !isnothing(es_ci)
        length(es_ci) == 2 || throw(ArgumentError("`es_ci` must have 2 elements (low, high) (key '$key')"))
        raw["es_ci_low"] = Float64(es_ci[1])
        raw["es_ci_high"] = Float64(es_ci[2])
    end
    m_sep = means_sep == " vs. " ? nothing : String(means_sep)
    return _put_entry!(store, key, ReportEntry(:ttest, raw; meta = _meta(;
        unit = String(unit), signed, digits, show_bf, orientation, means_sep = m_sep,
        show_ci = show_ci ? true : nothing,
        es_ci_level = isnothing(es_ci_level) ? nothing : Float64(es_ci_level),
    )))
end

function _record_regression!(
    store::ReportStore,
    key::AbstractString;
    b::Real,
    se::Real,
    p::Real,
    z::Union{Real,Nothing} = nothing,
    t::Union{Real,Nothing} = nothing,
    df::Union{Real,Nothing} = nothing,
    ci::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    show_ci::Bool = false,
    standardized::Bool = false,
    or::Union{Real,Nothing} = nothing,
    or_ci::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    odds_ratio::Bool = false,
    show_or::Bool = false,
    exp_b::Union{Real,Nothing} = nothing,
    exp_ci::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    exp_label::Symbol = :OR,
    exp_ratio::Bool = false,
    show_exp::Bool = false,
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
)
    (isnothing(z) && isnothing(t)) && throw(ArgumentError("Regression report (key '$key') requires `z` or `t`"))
    exp_label in (:OR, :RR, :IRR, :HR) ||
        throw(ArgumentError("`exp_label` must be :OR, :RR, :IRR, or :HR, got :$exp_label"))
    raw = _raw(; b = Float64(b), se = Float64(se), stat = Float64(something(t, z)),
               stat_kind = isnothing(t) ? "z" : "t", p = Float64(p), df)
    _ci_raw!(raw, ci)
    ev = isnothing(exp_b) ? or : exp_b
    eci = isnothing(exp_ci) ? or_ci : exp_ci
    if (odds_ratio || exp_ratio) && isnothing(ev)
        ev = exp(Float64(b))
        if !isnothing(ci) && isnothing(eci)
            eci = (exp(Float64(ci[1])), exp(Float64(ci[2])))
        end
    end
    if !isnothing(ev)
        if exp_label === :OR
            raw["or"] = Float64(ev)
            isnothing(eci) || (raw["or_ci_low"] = Float64(eci[1]); raw["or_ci_high"] = Float64(eci[2]))
        else
            raw["exp_label"] = string(exp_label)
            raw["exp_b"] = Float64(ev)
            isnothing(eci) || (raw["exp_ci_low"] = Float64(eci[1]); raw["exp_ci_high"] = Float64(eci[2]))
        end
    end
    return _put_entry!(store, key, ReportEntry(:regression, raw; meta = _meta(;
        show_or, show_exp = show_exp ? true : nothing,
        show_ci = show_ci ? true : nothing, standardized = standardized ? true : nothing,
        unit = String(unit), signed, digits,
    )))
end

function _record_correlation!(
    store::ReportStore,
    key::AbstractString;
    r::Union{Real,Nothing} = nothing,
    rho::Union{Real,Nothing} = nothing,
    tau::Union{Real,Nothing} = nothing,
    p::Real,
    n::Union{Integer,Nothing} = nothing,
    df::Union{Real,Nothing} = nothing,
    ci::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    show_ci::Bool = false,
    partial::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
)
    count(!isnothing, (r, rho, tau)) == 1 ||
        throw(ArgumentError("Provide exactly one of `r`, `rho`, or `tau` (key '$key')"))
    val, meth = if !isnothing(r)
        (r, "pearson")
    elseif !isnothing(rho)
        (rho, "spearman")
    else
        (tau, "kendall")
    end
    raw = _raw(; r = Float64(val), p = Float64(p), n, df, method = meth)
    _ci_raw!(raw, ci)
    return _put_entry!(store, key, ReportEntry(:correlation, raw; meta = _meta(; partial, show_ci = show_ci ? true : nothing, digits)))
end

function _record_bf!(
    store::ReportStore,
    key::AbstractString;
    bf01::Union{Real,Nothing} = nothing,
    bf10::Union{Real,Nothing} = nothing,
    orientation::Symbol = isnothing(bf01) ? :bf10 : :bf01,
    digits::Union{Integer,Nothing} = nothing,
)
    (isnothing(bf01) && isnothing(bf10)) && throw(ArgumentError("Provide `bf01` and/or `bf10` (key '$key')"))
    return _put_entry!(store, key, ReportEntry(:bayes_factor, _raw(; bf01, bf10); meta = _meta(; orientation, digits)))
end

function _record_chisq!(
    store::ReportStore,
    key::AbstractString;
    chisq::Real,
    df::Real,
    p::Real,
    n::Union{Integer,Nothing} = nothing,
    V::Union{Real,Nothing} = nothing,
    phi::Union{Real,Nothing} = nothing,
    w::Union{Real,Nothing} = nothing,
)
    return _put_entry!(store, key, ReportEntry(:chisq, _raw(; chisq = Float64(chisq), df = Float64(df), p = Float64(p), n, V, phi, w)))
end

function _record_stat!(
    store::ReportStore,
    key::AbstractString;
    stat::Union{Symbol,AbstractString},
    value::Real,
    df::Union{Real,AbstractVector{<:Real},Tuple,Nothing} = nothing,
    p::Union{Real,Nothing} = nothing,
    ci::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    es::Union{Real,Nothing} = nothing,
    es_name::Union{Symbol,AbstractString,Nothing} = nothing,
    extra::Union{NamedTuple,AbstractDict} = (;),
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
)
    raw = _raw(; stat = string(stat), value = Float64(value), p, es, es_name = isnothing(es_name) ? nothing : string(es_name))
    isnothing(df) || (raw["df"] = df isa Real ? Float64(df) : Any[Float64(x) for x in df])
    _ci_raw!(raw, ci)
    if !isempty(extra)
        raw["extra"] = OrderedDict{String,Any}(string(k) => Float64(v) for (k, v) in pairs(extra))
    end
    return _put_entry!(store, key, ReportEntry(:stat, raw; meta = _meta(; unit = String(unit), signed, digits)))
end

function _record_posterior!(
    store::ReportStore,
    key::AbstractString;
    median::Union{Real,Nothing} = nothing,
    mean::Union{Real,Nothing} = nothing,
    hdi::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    cri::Union{Tuple{Real,Real},AbstractVector{<:Real},Nothing} = nothing,
    pd::Union{Real,Nothing} = nothing,
    rope::Union{Real,Nothing} = nothing,
    rhat::Union{Real,Nothing} = nothing,
    ess::Union{Real,Nothing} = nothing,
    interval_level::Union{Real,Nothing} = nothing,
    show_pd::Bool = true,
    show_rope::Bool = false,
    show_rhat::Bool = false,
    show_ess::Bool = false,
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
)
    if !isnothing(pd)
        (0.0 <= Float64(pd) <= 1.0) ||
            throw(ArgumentError("`pd` must be a proportion in [0, 1], got $(pd) (key '$key')"))
    end
    if !isnothing(rope)
        (0.0 <= Float64(rope) <= 1.0) ||
            throw(ArgumentError("`rope` must be a proportion in [0, 1], got $(rope) (key '$key')"))
    end
    raw = _raw(; median, mean, pd, rope, rhat, ess)
    if !isnothing(hdi)
        length(hdi) == 2 || throw(ArgumentError("`hdi` must have 2 elements (low, high) (key '$key')"))
        raw["hdi_low"] = Float64(hdi[1])
        raw["hdi_high"] = Float64(hdi[2])
    end
    if !isnothing(cri)
        length(cri) == 2 || throw(ArgumentError("`cri` must have 2 elements (low, high) (key '$key')"))
        raw["cri_low"] = Float64(cri[1])
        raw["cri_high"] = Float64(cri[2])
    end
    meta = _meta(;
        unit = String(unit), signed, digits,
        interval_level = isnothing(interval_level) ? nothing : Float64(interval_level),
        show_pd = show_pd ? nothing : false,
        show_rope = show_rope ? true : nothing,
        show_rhat = show_rhat ? true : nothing,
        show_ess = show_ess ? true : nothing,
    )
    return _put_entry!(store, key, ReportEntry(:posterior, raw; meta = meta))
end

# ── Keyword & NamedTuple inference ──────────────────────────────────────────────────────

const _STAT_KWARG_KEYS = Set{Symbol}([:F, :Fc, :b, :t, :r, :rho, :tau, :mean, :median, :count, :range, :low, :bf01, :bf10, :chisq, :mauchly_w, :hdi, :cri, :pd, :rope, :stat, :p])
const _STAT_META_KWARGS = Set{Symbol}([:p, :df, :ci, :es, :es_name, :extra, :unit, :signed, :digits])
const _ES_SYMBOLS = Set{Symbol}([:etap2, :etag2, :eta2, :omega2, :epsilon2, :dz, :d, :g])

_has_stat_kwarg(kwargs) = any(k -> (k in _STAT_KWARG_KEYS || (haskey(SYMBOLS, k) && !(k in _STAT_META_KWARGS))), keys(kwargs))

function _record_symbol_stat!(store::ReportStore, key::AbstractString, kwargs)
    ks = collect(Symbol, keys(kwargs))
    # Standalone (optionally labelled) p-values: `p = v`, `p = v, label = :p_min`, `p_min = v`, `p_adj = v`, `p_fwer = v`
    p_keys = [k for k in ks if k === :p || k in P_LABELS]
    if length(p_keys) == 1 && all(k -> k === p_keys[1] || k === :label, ks)
        pk = p_keys[1]
        lbl = pk === :p ? Symbol(get(kwargs, :label, :p)) : pk
        (pk !== :p && haskey(kwargs, :label)) &&
            throw(ArgumentError("Use either `$(pk) = ...` or `p = ..., label = ...`, not both (key '$key')"))
        return _record_scalar!(store, key, kwargs[pk]; is_p = true, is_int = false, p_label = lbl)
    end
    sym_keys = [k for k in ks if haskey(SYMBOLS, k) && !(k in _STAT_META_KWARGS)]
    if isempty(sym_keys) && :p in ks
        throw(ArgumentError("Unexpected keyword(s) alongside standalone `p`: $(filter(!=(:p), ks)) (key '$key')"))
    end
    isempty(sym_keys) && throw(ArgumentError("Cannot infer statistic kind from keywords $(ks) (key '$key')"))

    primary = sym_keys[1]
    extra = OrderedDict{Symbol,Float64}()
    rest = Pair{Symbol,Any}[]
    es_override = nothing
    es_name_override = nothing
    has_es = :es in ks
    for (k, v) in pairs(kwargs)
        if k === primary
            continue
        elseif k in sym_keys
            if k in _ES_SYMBOLS && !has_es && isnothing(es_override)
                es_override, es_name_override = v, k
            else
                extra[k] = Float64(v)
            end
        elseif k === :extra
            for (ek, ev) in pairs(v)
                extra[Symbol(ek)] = Float64(ev)
            end
        else
            push!(rest, k => v)
        end
    end
    if !isnothing(es_override)
        push!(rest, :es => es_override, :es_name => es_name_override)
    end
    isempty(extra) || push!(rest, :extra => extra)
    return _record_stat!(store, key; stat = primary, value = kwargs[primary], rest...)
end

function _report_kwargs!(store::ReportStore, key::AbstractString, kwargs)
    ks = keys(kwargs)
    (:F in ks || :Fc in ks)     && return _record_anova!(store, key; kwargs...)
    :b in ks                    && return _record_regression!(store, key; kwargs...)
    :t in ks                    && return _record_ttest!(store, key; kwargs...)
    (:r in ks || :rho in ks || :tau in ks) && return _record_correlation!(store, key; kwargs...)
    (:hdi in ks || :cri in ks || :pd in ks || :rope in ks) && return _record_posterior!(store, key; kwargs...)
    (:mean in ks || :median in ks) && return _record_descriptives!(store, key; kwargs...)
    :count in ks                && return _record_proportion!(store, key; kwargs...)
    (:range in ks || :low in ks) && return _record_range!(store, key; kwargs...)
    (:bf01 in ks || :bf10 in ks) && return _record_bf!(store, key; kwargs...)
    :chisq in ks                && return _record_chisq!(store, key; kwargs...)
    :mauchly_w in ks            && return _record_mauchly!(store, key; kwargs...)
    :stat in ks                 && return _record_stat!(store, key; kwargs...)
    return _record_symbol_stat!(store, key, kwargs)
end

function _report_namedtuple!(store::ReportStore, key::AbstractString, nt::NamedTuple; sign_from_t::Bool = true, kwargs...)
    if (hasproperty(nt, :F) || hasproperty(nt, :Fc)) && hasproperty(nt, :p)
        _record_anova!(
            store, key;
            F = _field(nt, :F), Fc = _field(nt, :Fc),
            df = _field(nt, :df), df1 = _field(nt, :df1, :dfn, :DFn), df2 = _field(nt, :df2, :dfd, :DFd), p = nt.p,
            etap2 = _field(nt, :etap2, :η²ₚ), etag2 = _field(nt, :etag2, :η²G),
            eta2 = _field(nt, :eta2, :η²), omega2 = _field(nt, :omega2, :ω²),
            epsilon = _field(nt, :epsilon, :ε), eps_gg = _field(nt, :eps_gg), eps_hf = _field(nt, :eps_hf),
            mauchly_w = _field(nt, :mauchly_w), mauchly_p = _field(nt, :mauchly_p),
            mse = _field(nt, :mse, :MSE), ssn = _field(nt, :ssn, :SSn), ssd = _field(nt, :ssd, :SSd),
            n = _field(nt, :n, :n_id), kwargs...,
        )
    elseif hasproperty(nt, :b) || hasproperty(nt, :log_or) ||
           (hasproperty(nt, :Estimate) && (hasproperty(nt, :SE) || hasproperty(nt, :se)) &&
            !hasproperty(nt, :dz) && !hasproperty(nt, :d) && !hasproperty(nt, :g) &&
            (hasproperty(nt, :z) || hasproperty(nt, :t)))
        lo, hi = _field(nt, :ci_low, :Lower), _field(nt, :ci_high, :Upper)
        olo, ohi = _field(nt, :or_ci_low, :OR_ci_low), _field(nt, :or_ci_high, :OR_ci_high)
        _record_regression!(
            store, key;
            b = _field(nt, :b, :log_or, :Estimate), se = _field(nt, :se, :SE), p = nt.p,
            z = _field(nt, :z), t = _field(nt, :t), df = _field(nt, :df),
            ci = (isnothing(lo) || isnothing(hi)) ? nothing : (lo, hi),
            or = _field(nt, :or, :OR),
            or_ci = (isnothing(olo) || isnothing(ohi)) ? nothing : (olo, ohi),
            kwargs...,
        )
    elseif hasproperty(nt, :t) && hasproperty(nt, :df) && hasproperty(nt, :p)
        t = Float64(nt.t)
        signfix(v) = isnothing(v) ? nothing : ((sign_from_t && v >= 0 && isfinite(t) && t != 0) ? copysign(Float64(v), t) : Float64(v))
        lo, hi = _field(nt, :ci_low, :Lower), _field(nt, :ci_high, :Upper)
        _record_ttest!(
            store, key;
            t = t, df = nt.df, p = nt.p,
            dz = signfix(_field(nt, :dz)), d = signfix(_field(nt, :d)), g = signfix(_field(nt, :g)),
            diff = _field(nt, :diff, :Estimate), se = _field(nt, :se, :SE),
            ci = (isnothing(lo) || isnothing(hi)) ? nothing : (lo, hi),
            means = _field(nt, :means), m1 = _field(nt, :m1), m2 = _field(nt, :m2),
            sds = _field(nt, :sds), sd1 = _field(nt, :sd1), sd2 = _field(nt, :sd2),
            bf01 = _field(nt, :bf01), bf10 = _field(nt, :bf10),
            kwargs...,
        )
    elseif hasproperty(nt, :mauchly_w) && hasproperty(nt, :p)
        _record_mauchly!(store, key; mauchly_w = nt.mauchly_w, p = nt.p, kwargs...)
    elseif hasproperty(nt, :r) || hasproperty(nt, :rho) || hasproperty(nt, :tau)
        lo, hi = _field(nt, :ci_low, :Lower), _field(nt, :ci_high, :Upper)
        _record_correlation!(
            store, key;
            r = _field(nt, :r), rho = _field(nt, :rho), tau = _field(nt, :tau), p = nt.p,
            n = _field(nt, :n), df = _field(nt, :df),
            ci = (isnothing(lo) || isnothing(hi)) ? nothing : (lo, hi),
            kwargs...,
        )
    elseif hasproperty(nt, :hdi) || hasproperty(nt, :cri) || hasproperty(nt, :hdi_low) || hasproperty(nt, :cri_low) || hasproperty(nt, :pd)
        hlo, hhi = _field(nt, :hdi_low), _field(nt, :hdi_high)
        clo, chi = _field(nt, :cri_low), _field(nt, :cri_high)
        _record_posterior!(
            store, key;
            median = _field(nt, :median), mean = _field(nt, :mean),
            hdi = isnothing(_field(nt, :hdi)) ? ((isnothing(hlo) || isnothing(hhi)) ? nothing : (hlo, hhi)) : nt.hdi,
            cri = isnothing(_field(nt, :cri)) ? ((isnothing(clo) || isnothing(chi)) ? nothing : (clo, chi)) : nt.cri,
            pd = _field(nt, :pd), rope = _field(nt, :rope), rhat = _field(nt, :rhat), ess = _field(nt, :ess),
            kwargs...,
        )
    elseif hasproperty(nt, :mean) || hasproperty(nt, :median)
        lo, hi = _field(nt, :ci_low, :Lower), _field(nt, :ci_high, :Upper)
        _record_descriptives!(
            store, key;
            mean = _field(nt, :mean), sd = _field(nt, :sd), sem = _field(nt, :sem),
            median = _field(nt, :median), iqr = _field(nt, :iqr),
            q1 = _field(nt, :q1, :Q1), q3 = _field(nt, :q3, :Q3),
            min = _field(nt, :min), max = _field(nt, :max), n = _field(nt, :n),
            ci = (isnothing(lo) || isnothing(hi)) ? nothing : (lo, hi),
            kwargs...,
        )
    elseif hasproperty(nt, :bf01) || hasproperty(nt, :bf10)
        _record_bf!(store, key; bf01 = _field(nt, :bf01), bf10 = _field(nt, :bf10), kwargs...)
    elseif hasproperty(nt, :chisq)
        _record_chisq!(store, key; chisq = nt.chisq, df = nt.df, p = nt.p, n = _field(nt, :n),
                       V = _field(nt, :V), phi = _field(nt, :phi), w = _field(nt, :w), kwargs...)
    elseif hasproperty(nt, :count) && hasproperty(nt, :total)
        _record_proportion!(store, key; count = nt.count, total = nt.total, pct = _field(nt, :pct), p = _field(nt, :p), kwargs...)
    elseif hasproperty(nt, :low) && hasproperty(nt, :high)
        _record_range!(store, key; low = nt.low, high = nt.high, kwargs...)
    else
        throw(ArgumentError("Cannot infer statistic kind from NamedTuple with keys $(keys(nt)) (key '$key')"))
    end
    return nt
end

# ── Unified public `report!` API ────────────────────────────────────────────────────────

"""
    report!(key::AbstractString, x; kwargs...) -> x
    report!(key::AbstractString; stat_kwargs...) -> ReportEntry
    report!(key::AbstractString; option_kwargs...) -> Function   # curried for `x |> report!("key")`
    report!(store::ReportStore, key::AbstractString, x; kwargs...) -> x
    report!(store::ReportStore, key::AbstractString; kwargs...)

Record a statistical result, scalar, table, or model under `key` (returns `x` unchanged so it
composes naturally with `|>` and assignments).

# Forms
- **Objects & tables** (passthrough): `anova(...) |> report!("rt")`, `df |> report!("tbl"; p_cols = [:p])`,
  `report!("anova_summary", ReportTable(headers, rows; caption = "..."))`, `report!("n", 47)`.
- **Keyword statistics** (kind inferred from keywords):
  - ANOVA: `report!("exp1.cond"; F = 54.72, df = (1, 46), p = 2.1e-9, etap2 = 0.543)`
  - t-test: `report!("rt.sem"; t = 4.43, df = 46, p = 5.6e-5, dz = 0.65)`
  - Regression / contrast: `report!("glmm"; b = 1.13, se = 0.23, z = 5.02, p = 5.2e-7)`
  - Correlation: `report!("cor"; r = 0.45, p = 0.002, df = 45)`
  - Descriptives: `report!("amp"; mean = 1.94, sd = 3.43, unit = "μV")`
  - Proportion / range / BF / χ²: `count=34, total=47`, `range=(18, 34)`, `bf01=6.29`, `chisq=8.41, df=2, p=0.015`
  - Any symbol in the symbol table: `report!("kw"; H = 8.41, df = 2, p = 0.015, epsilon2 = 0.12)`
- **Package extensions**: `AnovaFun` (`effect`, `effect_map`, `factor`, `level`, `contrast`, `context`),
  `MixedModels` / `GLM` (`term`, `coef_map`, `show_or`), and `HypothesisTests` work automatically.

Configure where results go via `ReportFun.toml` in your project root or [`report_to`](@ref).
"""
function report!(store::ReportStore, key::AbstractString, entry::ReportEntry)
    _put_entry!(store, key, entry)
    return entry
end

function report!(store::ReportStore, key::AbstractString, tbl::ReportTable)
    _put_table!(store, _with_name(tbl, key))
    return tbl
end

function report!(store::ReportStore, tbl::ReportTable)
    isempty(tbl.name) && throw(ArgumentError("Pass a table name: `report!(store, \"name\", table)`"))
    _put_table!(store, tbl)
    return tbl
end

function report!(store::ReportStore, key::AbstractString, value::Union{Real,AbstractString}; kwargs...)
    _record_scalar!(store, key, value; kwargs...)
    return value
end

function report!(store::ReportStore, key::AbstractString, nt::NamedTuple; kwargs...)
    return _report_namedtuple!(store, key, nt; kwargs...)
end

const _DESC_COL_CANDIDATES = (
    :mean => (:mean, :M, :Mean),
    :sd => (:sd, :SD),
    :sem => (:sem, :SEM, :se, :SE, :err),
    :median => (:median, :Mdn, :Median),
    :iqr => (:iqr, :IQR),
    :q1 => (:q1, :Q1, :q25),
    :q3 => (:q3, :Q3, :q75),
    :min => (:min, :Min),
    :max => (:max, :Max),
    :ci_low => (:ci_low, :Lower, :lower),
    :ci_high => (:ci_high, :Upper, :upper),
    :n => (:n, :N),
)

function _is_contrast_table(avail::Set{Symbol})::Bool
    has_stat_p = ((:t in avail) && (Symbol("Pr(>|t|)") in avail)) ||
                 ((:z in avail) && (Symbol("Pr(>|z|)") in avail))
    return has_stat_p && (:err in avail || :SE in avail || :se in avail)
end

function _report_table_contrasts!(
    store::ReportStore,
    key::AbstractString,
    tbl;
    key_cols::Union{Symbol,AbstractVector{Symbol}},
    col_map::Union{AbstractDict,Nothing} = nothing,
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
)
    kcols = key_cols isa Symbol ? Symbol[key_cols] : collect(Symbol, key_cols)
    rt = Tables.rowtable(tbl)
    avail = Set{Symbol}(propertynames(first(rt)))
    stat_reserved = Set{Symbol}([
        :err, :SE, :se, :dof, :df, :t, :z,
        Symbol("Pr(>|t|)"), Symbol("Pr(>|z|)"), :p, :p_adj,
        :lower, :upper, :Lower, :Upper,
    ])

    est_col = if !isnothing(col_map) && haskey(col_map, :diff)
        Symbol(col_map[:diff])
    elseif !isnothing(col_map) && haskey(col_map, :estimate)
        Symbol(col_map[:estimate])
    else
        cands = [c for c in propertynames(first(rt)) if !(c in kcols) && !(c in stat_reserved)]
        length(cands) == 1 ? cands[1] : throw(ArgumentError("Cannot infer estimate column in contrast table; pass `col_map = Dict(:diff => :col)`"))
    end
    se_col = :err in avail ? :err : (:SE in avail ? :SE : :se)
    stat_col = (:t in avail && Symbol("Pr(>|t|)") in avail) ? :t : :z
    p_col = if stat_col === :t && Symbol("Pr(>|t|)") in avail
        Symbol("Pr(>|t|)")
    elseif Symbol("Pr(>|z|)") in avail
        Symbol("Pr(>|z|)")
    elseif :p_adj in avail
        :p_adj
    else
        :p
    end
    df_col = :dof in avail ? :dof : (:df in avail ? :df : nothing)
    lo_col = :lower in avail ? :lower : (:Lower in avail ? :Lower : nothing)
    hi_col = :upper in avail ? :upper : (:Upper in avail ? :Upper : nothing)

    seen = Dict{String,Int}()
    for r in rt
        base_suf = join([_slugify(replace(string(getproperty(r, kc)), " > " => "_vs_")) for kc in kcols], "_")
        cnt = get(seen, base_suf, 0) + 1
        seen[base_suf] = cnt
        suf = cnt == 1 ? base_suf : "$(base_suf)_$(cnt)"
        full_k = isempty(key) ? suf : "$(key).$(suf)"

        est = Float64(getproperty(r, est_col))
        se = Float64(getproperty(r, se_col))
        stat_v = Float64(getproperty(r, stat_col))
        p_v = Float64(getproperty(r, p_col))
        df_raw = isnothing(df_col) ? nothing : getproperty(r, df_col)
        df_v = (isnothing(df_raw) || ismissing(df_raw)) ? Inf : Float64(df_raw)
        lo_raw = isnothing(lo_col) ? nothing : getproperty(r, lo_col)
        hi_raw = isnothing(hi_col) ? nothing : getproperty(r, hi_col)
        ci = (!isnothing(lo_raw) && !ismissing(lo_raw) && !isnothing(hi_raw) && !ismissing(hi_raw)) ?
             (Float64(lo_raw), Float64(hi_raw)) : nothing

        if stat_col === :t && isfinite(df_v)
            _record_ttest!(store, full_k; t = stat_v, df = df_v, p = p_v, diff = est, se = se, ci = ci, unit = unit, signed = signed, digits = digits)
        else
            _record_regression!(store, full_k; b = est, se = se, z = stat_v, p = p_v, ci = ci, unit = unit, signed = signed, digits = digits)
        end
    end

    if table !== false
        tname = table === true ? (isempty(key) ? "contrasts" : String(key)) : String(table)
        _put_table!(store, ReportTable(tname, tbl; p_cols = Set{Symbol}([p_col]), style = store.style, table_kwargs...))
    end
    return tbl
end

function _report_table_descriptives!(
    store::ReportStore,
    key::AbstractString,
    tbl;
    key_cols::Union{Symbol,AbstractVector{Symbol}},
    col_map::Union{AbstractDict,Nothing} = nothing,
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
    scale::Real = 1.0,
    display::Symbol = :auto,
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
)
    kcols = key_cols isa Symbol ? Symbol[key_cols] : collect(Symbol, key_cols)
    isempty(kcols) && throw(ArgumentError("`key_cols` must contain at least one column"))
    rt = Tables.rowtable(tbl)
    isempty(rt) && throw(ArgumentError("Cannot record descriptives from an empty table"))
    avail = Set{Symbol}(propertynames(first(rt)))
    for kc in kcols
        kc in avail || throw(ArgumentError("Key column :$kc not found in table (available: $(collect(avail)))"))
    end

    if _is_contrast_table(avail) && (isnothing(col_map) || !haskey(col_map, :mean))
        return _report_table_contrasts!(store, key, tbl; key_cols, col_map, unit, signed, digits, table, table_kwargs)
    end

    resolved_cols = Dict{Symbol,Symbol}()
    for (field, cands) in _DESC_COL_CANDIDATES
        if !isnothing(col_map) && haskey(col_map, field)
            c = Symbol(col_map[field])
            c in avail || throw(ArgumentError("Mapped column :$c for :$field not found in table"))
            resolved_cols[field] = c
        else
            for c in cands
                if c in avail && !(c in kcols)
                    resolved_cols[field] = c
                    break
                end
            end
        end
    end
    # Auto-detect single response column in Effects.emmeans tables (has :err + one extra numeric column)
    if !haskey(resolved_cols, :mean) && !haskey(resolved_cols, :median) && (:err in avail)
        em_reserved = Set{Symbol}([:err, :dof, :lower, :upper, :Lower, :Upper])
        rem = [c for c in propertynames(first(rt)) if !(c in kcols) && !(c in em_reserved)]
        length(rem) == 1 && (resolved_cols[:mean] = rem[1])
    end
    (haskey(resolved_cols, :mean) || haskey(resolved_cols, :median)) ||
        throw(ArgumentError("Batch descriptives table requires a mean (`:mean`/`:M`/`:Mean`) or median (`:median`/`:Mdn`) column, or pass `col_map`"))

    seen = Dict{String,Int}()
    for r in rt
        base_suf = join([_slugify(string(getproperty(r, kc))) for kc in kcols], "_")
        cnt = get(seen, base_suf, 0) + 1
        seen[base_suf] = cnt
        suf = cnt == 1 ? base_suf : "$(base_suf)_$(cnt)"
        full_k = isempty(key) ? suf : "$(key).$(suf)"

        get_val(f) = haskey(resolved_cols, f) ? (v = getproperty(r, resolved_cols[f]); (ismissing(v) || isnothing(v)) ? nothing : v) : nothing
        lo, hi = get_val(:ci_low), get_val(:ci_high)
        ci = (isnothing(lo) || isnothing(hi)) ? nothing : (lo, hi)
        _record_descriptives!(
            store, full_k;
            mean = get_val(:mean), sd = get_val(:sd), sem = get_val(:sem),
            median = get_val(:median), iqr = get_val(:iqr),
            q1 = get_val(:q1), q3 = get_val(:q3),
            min = get_val(:min), max = get_val(:max),
            n = get_val(:n), ci = ci,
            scale = scale, unit = unit, signed = signed, digits = digits, display = display,
        )
    end

    if table !== false
        tname = table === true ? (isempty(key) ? "descriptives" : String(key)) : String(table)
        t_dig = isnothing(digits) ? style_config(store.style).desc_digits : Int(digits)
        _put_table!(store, ReportTable(tname, tbl; digits = t_dig, style = store.style, table_kwargs...))
    end
    return tbl
end

function _record_lrt!(
    store::ReportStore,
    key::AbstractString,
    lrt;
    n_models::Int,
    comparison::Union{Integer,Nothing} = nothing,
    names::Union{AbstractVector{<:AbstractString},Nothing} = nothing,
    table::Union{Bool,AbstractString} = false,
    table_kwargs::NamedTuple = (;),
    default_table_name::AbstractString = "lrt",
)
    n_models >= 2 || throw(ArgumentError("Likelihood-ratio test requires at least 2 models"))
    n_cmp = n_models - 1
    function _rec_step(k::AbstractString, idx::Int)
        chi = 2.0 * abs(Float64(lrt.loglikelihood[idx + 1]) - Float64(lrt.loglikelihood[idx]))
        ddf = abs(Int(lrt.dof[idx + 1]) - Int(lrt.dof[idx]))
        _record_chisq!(store, k; chisq = chi, df = ddf, p = Float64(lrt.pval[idx + 1]), n = Int(lrt.nobs))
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
            String[_slugify(s) for s in names]
        end
        pre = isempty(key) ? "" : key * "."
        for idx in 1:n_cmp
            _rec_step(pre * step_names[idx], idx)
        end
    end
    if table !== false
        tname = table === true ? (isempty(key) ? String(default_table_name) : String(key)) : String(table)
        tbl = ReportTable(tname, lrt; style = store.style, table_kwargs...)
        _put_table!(store, tbl)
    end
    return lrt
end

function report!(store::ReportStore, key::AbstractString, x; kwargs...)
    if Tables.istable(x)
        if haskey(kwargs, :key_cols) && !isnothing(kwargs[:key_cols])
            return _report_table_descriptives!(store, key, x; kwargs...)
        end
        _put_table!(store, ReportTable(key, x; style = store.style, kwargs...))
        return x
    end
    throw(ArgumentError(
        "No report! method for $(typeof(x)). If it is from a supported package (AnovaFun, MixedModels, GLM, HypothesisTests, StatsBase), " *
        "ensure that package is loaded; otherwise pass keyword arguments (e.g. `report!(key; F=..., df=..., p=...)`) " *
        "or define `ReportFun.report!(store::ReportStore, key::AbstractString, x::$(typeof(x)); kwargs...)`.",
    ))
end

function report!(store::ReportStore, key::AbstractString; kwargs...)
    _has_stat_kwarg(kwargs) && return _report_kwargs!(store, key, kwargs)
    return x -> report!(store, key, x; kwargs...)
end

function report!(key::AbstractString, x; kwargs...)
    sess = _active_session()
    res = report!(sess.store, _apply_prefix(sess, key), x; kwargs...)
    _after_record!(sess)
    return res
end

function report!(tbl::ReportTable)
    isempty(tbl.name) && throw(ArgumentError("Pass a table name: `report!(\"name\", table)`"))
    sess = _active_session()
    report!(sess.store, _apply_prefix(sess, tbl.name), tbl)
    _after_record!(sess)
    return tbl
end

function report!(key::AbstractString; kwargs...)
    if _has_stat_kwarg(kwargs)
        sess = _active_session()
        entry = _report_kwargs!(sess.store, _apply_prefix(sess, key), kwargs)
        _after_record!(sess)
        return entry
    end
    return x -> report!(key, x; kwargs...)
end

# ── Read / preview helper (`report`) ────────────────────────────────────────────────────

"""
    report() -> ReportStore
    report(key::AbstractString; style = nothing, target::Symbol = :text) -> String
    report(store::ReportStore, key::AbstractString; style = store.style, target::Symbol = :text) -> String

Inspect the active store (`report()`) or preview how `key` (or a sub-key such as `"exp1.cond.p"`)
renders on `target` (`:text`, `:latex`, `:markdown`, `:html`, `:typst`).
"""
report() = _active_session().store

function report(
    store::ReportStore,
    key::AbstractString;
    style::AbstractReportStyle = store.style,
    target::Symbol = :text,
)::String
    val = _resolve_key(store, String(key), style, target)
    isnothing(val) && throw(KeyError("Report key '$key' not found in ReportStore"))
    return val
end

function report(
    key::AbstractString;
    style::Union{AbstractReportStyle,Nothing} = nothing,
    target::Symbol = :text,
)::String
    sess = _active_session()
    st = isnothing(style) ? sess.store.style : style
    k = String(key)
    val = _resolve_key(sess.store, k, st, target)
    if isnothing(val)
        pk = _apply_prefix(sess, k)
        pk != k && (val = _resolve_key(sess.store, pk, st, target))
    end
    isnothing(val) && throw(KeyError("Report key '$key' not found in ReportStore"))
    return val
end

"""
    format_stat(; style = APA7(), target::Symbol = :text, kwargs...) -> String
    format_stat(style::AbstractReportStyle; target::Symbol = :text, kwargs...) -> String
    format_stat(x; style = APA7(), target::Symbol = :text, kwargs...) -> String
    format_stat(x, style::AbstractReportStyle; target::Symbol = :text, kwargs...) -> String

Store-free formatter for any statistic accepted by [`report!`](@ref) (keyword statistics,
`NamedTuple`s, or supported package results like `HypothesisTests` / `AnovaFun` / `GLM` / `MixedModels`).

```julia
ReportFun.format_stat(; F = 12.3, df = (1, 29), p = 0.001, etap2 = 0.30, target = :latex)
ReportFun.format_stat(paired_ttest(x, y); style = Nature(), target = :markdown)
```
"""
function format_stat(
    style::AbstractReportStyle;
    target::Symbol = :text,
    kwargs...,
)::String
    tmp = ReportStore(nothing; source = nothing, style = style, replace_source = false)
    report!(tmp, "_"; kwargs...)
    return report(tmp, "_"; style = style, target = target)
end

function format_stat(;
    style::AbstractReportStyle = APA7(),
    target::Symbol = :text,
    kwargs...,
)::String
    return format_stat(style; target = target, kwargs...)
end

function format_stat(
    x,
    style::AbstractReportStyle;
    target::Symbol = :text,
    kwargs...,
)::String
    tmp = ReportStore(nothing; source = nothing, style = style, replace_source = false)
    report!(tmp, "_", x; kwargs...)
    return report(tmp, "_"; style = style, target = target)
end

function format_stat(
    x;
    style::AbstractReportStyle = APA7(),
    target::Symbol = :text,
    kwargs...,
)::String
    return format_stat(x, style; target = target, kwargs...)
end

# ── `@report` macro ─────────────────────────────────────────────────────────────────────

function _lhs_key(lhs)::String
    lhs isa Symbol && return string(lhs)
    if lhs isa Expr && lhs.head === :(::) && lhs.args[1] isa Symbol
        return string(lhs.args[1])
    end
    throw(ArgumentError("@report assignment target must be a variable name, got `$lhs`"))
end

function _parse_macro_kw(ex)
    if ex isa Expr && (ex.head === :(=) || ex.head === :kw) && ex.args[1] isa Symbol
        return Expr(:kw, ex.args[1], esc(ex.args[2]))
    end
    throw(ArgumentError("@report expected a keyword argument `k = v`, got `$ex`"))
end

"""
    @report var = expr [kw = val ...]
    @report "key" var = expr [kw = val ...]
    @report "key" expr [kw = val ...]
    @report var

Record a result inline with minimal visual noise.

```julia
@report "rt" aov = anova(df, :rt, :subject; within = [:cond, :dose])
@report "lmm.cond" fit = fit(MixedModel, f, df) term = :cond unit = "μV"
@report n_subj = length(unique(df.subject))   # records under "n_subj" (with active prefix)
@report aov                                   # records existing variable under "aov"
```
"""
macro report(args...)
    isempty(args) && throw(ArgumentError("@report requires at least one argument"))
    rf = GlobalRef(ReportFun, :report!)

    semicolon_kws = Any[]
    pos = Any[]
    for (i, a) in enumerate(args)
        if i == 1 && a isa Expr && a.head === :parameters
            for kw in a.args
                push!(semicolon_kws, _parse_macro_kw(kw))
            end
        else
            push!(pos, a)
        end
    end
    isempty(pos) && throw(ArgumentError("@report requires a key or assignment"))

    if length(pos) == 1 && !isempty(semicolon_kws) && !(pos[1] isa Expr && pos[1].head === :(=))
        return Expr(:call, rf, Expr(:parameters, semicolon_kws...), esc(pos[1]))
    end

    if pos[1] isa Expr && pos[1].head === :(=)
        lhs, rhs = pos[1].args[1], pos[1].args[2]
        key_str = _lhs_key(lhs)
        kws = vcat(semicolon_kws, Any[_parse_macro_kw(a) for a in pos[2:end]])
        call = isempty(kws) ? Expr(:call, rf, key_str, esc(rhs)) :
                              Expr(:call, rf, Expr(:parameters, kws...), key_str, esc(rhs))
        return Expr(:(=), esc(lhs), call)
    end

    if length(pos) == 1
        pos[1] isa Symbol || throw(ArgumentError("@report with one argument expects a variable name or `var = expr`, got `$(pos[1])`"))
        return Expr(:call, rf, string(pos[1]), esc(pos[1]))
    end

    if pos[2] isa Expr && pos[2].head === :(=)
        lhs, rhs = pos[2].args[1], pos[2].args[2]
        kws = vcat(semicolon_kws, Any[_parse_macro_kw(a) for a in pos[3:end]])
        call = isempty(kws) ? Expr(:call, rf, esc(pos[1]), esc(rhs)) :
                              Expr(:call, rf, Expr(:parameters, kws...), esc(pos[1]), esc(rhs))
        return Expr(:(=), esc(lhs), call)
    end

    kws = vcat(semicolon_kws, Any[_parse_macro_kw(a) for a in pos[3:end]])
    return isempty(kws) ? Expr(:call, rf, esc(pos[1]), esc(pos[2])) :
                          Expr(:call, rf, Expr(:parameters, kws...), esc(pos[1]), esc(pos[2]))
end
