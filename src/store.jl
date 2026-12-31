const REPORTFUN_SCHEMA_VERSION = "0.1.0"

"""
    ReportRef(key::AbstractString)

Reference a recorded key (or sub-key such as `"exp1.cond.F"`) inside a [`ReportTable`](@ref)
cell or [`RichText`](@ref) so it resolves dynamically from a [`ReportStore`](@ref).
"""
struct ReportRef
    key::String
    ReportRef(key::AbstractString) = new(String(key))
end

"""
    Sym(name::Symbol, df)
    Sym(name::Symbol; df = nothing)

A target-agnostic statistical symbol for [`ReportTable`](@ref) headers, subheaders, cells,
captions, and notes. `name` is looked up in the symbol table (see [`register_symbol!`](@ref));
pass `df` (a number, tuple/vector of numbers, or string) to attach degrees of freedom, e.g.
`Sym(:F, (1, 46))` or `Sym(:t, 46)`.
"""
struct Sym
    name::Symbol
    df::Any
    function Sym(name::Symbol, df)
        norm_df = df isa Union{Tuple,AbstractVector} ? collect(Any, df) : df
        return new(name, norm_df)
    end
end
Sym(name::Symbol; df = nothing) = Sym(name, df)
Base.:(==)(a::Sym, b::Sym) = a.name === b.name && a.df == b.df

"""
    RawTarget(; latex = nothing, typst = nothing, markdown = nothing, html = nothing, text = nothing)

Per-target raw markup escape hatch for [`ReportTable`](@ref) headers, cells, captions, or notes
when [`Sym`](@ref) and [`RichText`](@ref) are not enough. Strings are spliced verbatim for the
matching target, falling back to `:text`, `:markdown`, or the first provided target.
"""
struct RawTarget
    targets::OrderedDict{Symbol,String}
end

function RawTarget(;
    latex::Union{AbstractString,Nothing} = nothing,
    typst::Union{AbstractString,Nothing} = nothing,
    markdown::Union{AbstractString,Nothing} = nothing,
    html::Union{AbstractString,Nothing} = nothing,
    text::Union{AbstractString,Nothing} = nothing,
)
    d = OrderedDict{Symbol,String}()
    for (k, v) in ((:latex, latex), (:typst, typst), (:markdown, markdown), (:html, html), (:text, text))
        isnothing(v) || (d[k] = String(v))
    end
    isempty(d) && throw(ArgumentError("RawTarget requires at least one target string"))
    return RawTarget(d)
end
Base.:(==)(a::RawTarget, b::RawTarget) = a.targets == b.targets

"""
    RichText(parts...)

Target-agnostic formatted text composed of plain `String`s, `Symbol`s (shorthand for [`Sym`](@ref)),
[`Sym`](@ref), [`RawTarget`](@ref), or [`ReportRef`](@ref) values. Use in [`ReportTable`](@ref)
headers, subheaders, cells, [`TableGroupRow`](@ref) labels, captions, and notes:

```julia
RichText(:M, " (", :SD, ") [μV]")
RichText("Effect sizes are partial ", :etap2, "; ", :bf01, " quantifies null evidence.")
```
"""
struct RichText
    parts::Vector{Any}
    RichText(parts::Vector{Any}) = new(Any[_norm_rich_part(p) for p in parts])
end
RichText(parts...) = RichText(Any[parts...])
Base.:(==)(a::RichText, b::RichText) = a.parts == b.parts

const TableText = Union{String,Sym,RichText,RawTarget}

function _norm_text(x)::TableText
    x isa Symbol && return Sym(x)
    x isa Pair{Symbol} && return Sym(x.first, x.second)
    x isa Tuple && return RichText(Any[x...])
    x isa AbstractString && return String(x)
    x isa TableText && return x
    throw(ArgumentError("Expected a String, Symbol, Pair{Symbol}, Tuple, Sym, RichText, or RawTarget; got $(typeof(x))"))
end

function _norm_rich_part(x)
    x isa ReportRef && return x
    return _norm_text(x)
end

"""
    TableGroupRow(label; add_space::Bool = true)

Full-width italic group header row inside a [`ReportTable`](@ref). `label` may be a plain
`String`, `Symbol`, [`Sym`](@ref), [`RichText`](@ref), or [`RawTarget`](@ref).
"""
struct TableGroupRow
    label::TableText
    add_space::Bool
    TableGroupRow(label; add_space::Bool = true) = new(_norm_text(label), add_space)
end
Base.:(==)(a::TableGroupRow, b::TableGroupRow) = a.label == b.label && a.add_space == b.add_space

"""
    LatexTableOptions(; floating = true, only_contents = false, environment = :tabular,
                      two_column = false, landscape = false, placement = "htbp",
                      font_size = "footnotesize")

LaTeX layout options attached to a [`ReportTable`](@ref) (and overrideable in [`render_table`](@ref)):
- `floating`: wrap in `\\begin{table}...\\end{table}` + `threeparttable` (`false` emits just the tabular body).
- `only_contents`: emit only header, rules, and body rows without `\\begin{tabular}` (like `xtable`/`psychReport`).
- `environment`: `:tabular` (default) or `:longtable` (multi-page table with repeated headers).
- `two_column`: use `table*` / `sidewaystable*` for two-column journals.
- `landscape`: use `sidewaystable` (or `\\begin{landscape}` around `longtable`).
- `placement`: float placement specifier (default `"htbp"`; `""` omits brackets).
- `font_size`: LaTeX size command without backslash (default `"footnotesize"`; `nothing` omits).
"""
Base.@kwdef struct LatexTableOptions
    floating::Bool = true
    only_contents::Bool = false
    environment::Symbol = :tabular
    two_column::Bool = false
    landscape::Bool = false
    placement::String = "htbp"
    font_size::Union{String,Nothing} = "footnotesize"
end

function _validate_latex_options(o::LatexTableOptions)::LatexTableOptions
    o.environment in (:tabular, :longtable) ||
        throw(ArgumentError("Unsupported LaTeX table environment :$(o.environment). Expected :tabular or :longtable."))
    return o
end

"""
    ReportTable

Publication table specification rendered to LaTeX (`booktabs` + `threeparttable` / `longtable`),
Pandoc/Quarto Markdown, and Typst. See the constructors documented in `tables.jl`.
"""
struct ReportTable
    name::String
    headers::Vector{TableText}
    subheaders::Union{Vector{TableText},Nothing}
    align::Vector{Symbol}
    rows::Vector{Any} # Vector{Any} rows or TableGroupRow
    indent_rows::Vector{Bool}
    caption::TableText
    label::String
    note::TableText
    note_macro::Symbol # :tablenotes (threeparttable) or :tablenote (apa7.cls)
    source::Union{String,Nothing}
    latex_options::LatexTableOptions
    spanners::Vector{Pair{TableText,UnitRange{Int}}}
end

_with_source(t::ReportTable, src::Union{String,Nothing}) = ReportTable(
    t.name, t.headers, t.subheaders, t.align, t.rows, t.indent_rows,
    t.caption, t.label, t.note, t.note_macro, src, t.latex_options, t.spanners,
)

_with_name(t::ReportTable, name::AbstractString) = ReportTable(
    String(name), t.headers, t.subheaders, t.align, t.rows, t.indent_rows,
    t.caption, t.label, t.note, t.note_macro, t.source, t.latex_options, t.spanners,
)

"""
    ReportStore(path = nothing; source = :auto, style = APA7(), replace_source = true, autoload = true)

Container for full-precision statistical results (`entries`) and publication tables (`tables`),
persisted to `path` (e.g. `"stats.json"`) plus a generated `"stats.rendered.json"`.

# Multi-script merging
Each entry is tagged with the `source` that recorded it. `source = :auto` (default) uses the
calling script's file name (e.g. `"analysis_behaviour"`); pass a string to set it explicitly or
`nothing` to disable tagging. With `replace_source = true`, entries that a previous run of the same
source recorded but the current run did not are removed on an explicit [`save!`](@ref) (or, for the
implicit `report!` session, on [`ReportFun.report_flush`](@ref) and at process exit — never during
intermediate autosaves). Entries from all other sources are preserved. Entries written earlier in
the same Julia session are never removed, so several stores or incremental `report!` calls per
script are safe. Call [`ReportFun.reset_session!`](@ref) to clean up stale keys when re-running
scripts in one REPL session.
"""
mutable struct ReportStore
    path::Union{String,Nothing}
    source::Union{String,Nothing}
    replace_source::Bool
    warn_overwrite::Bool
    style::AbstractReportStyle
    entries::OrderedDict{String,ReportEntry}
    tables::OrderedDict{String,ReportTable}
    dropped::Set{String}   # stale keys of this source skipped at load
    deleted::Set{String}   # keys explicitly deleted in this store
    recorded::Set{String}  # keys recorded through this store (tables as "table:<name>")
end

# Keys saved during this Julia session, per (abspath, source). Never treated as stale.
const _SESSION_WRITTEN = Dict{Tuple{String,String},Set{String}}()
const _SESSION_LOCK = ReentrantLock()

_session_keys(path::String, src::String) = lock(_SESSION_LOCK) do
    copy(get(_SESSION_WRITTEN, (path, src), Set{String}()))
end

function _infer_caller_file()::Union{String,Nothing}
    pkg_root = dirname(@__DIR__)
    src_dir = joinpath(pkg_root, "src")
    ext_dir = joinpath(pkg_root, "ext")
    for fr in stacktrace()
        f = string(fr.file)
        (isabspath(f) && endswith(f, ".jl")) || continue
        (startswith(f, src_dir) || startswith(f, ext_dir)) && continue
        occursin(joinpath("share", "julia"), f) && continue
        occursin(joinpath(".julia", "packages"), f) && continue
        return f
    end
    return nothing
end

function _infer_source()::Union{String,Nothing}
    f = _infer_caller_file()
    return isnothing(f) ? nothing : splitext(basename(f))[1]
end

function _resolve_source(source)::Union{String,Nothing}
    source === :auto && return _infer_source()
    isnothing(source) && return nothing
    return String(source)
end

function ReportStore(
    path::Union{AbstractString,Nothing} = nothing;
    source::Union{AbstractString,Symbol,Nothing} = :auto,
    style::AbstractReportStyle = APA7(),
    replace_source::Bool = true,
    warn_overwrite::Bool = true,
    autoload::Bool = true,
)
    p = isnothing(path) ? nothing : abspath(String(path))
    store = ReportStore(
        p, _resolve_source(source), replace_source, warn_overwrite, style,
        OrderedDict{String,ReportEntry}(), OrderedDict{String,ReportTable}(),
        Set{String}(), Set{String}(), Set{String}(),
    )
    if autoload && !isnothing(p) && isfile(p)
        disk = _read_raw_file(p)
        written = isnothing(store.source) ? Set{String}() : _session_keys(p, store.source)
        stale(k, src) = replace_source && !isnothing(store.source) && src == store.source && !(k in written)
        for (k, e) in disk.entries
            store.entries[k] = e
            stale(k, e.source) && push!(store.dropped, k)
        end
        for (k, t) in disk.tables
            store.tables[k] = t
            stale("table:" * k, t.source) && push!(store.dropped, "table:" * k)
        end
    end
    return store
end

function _validate_key(key::AbstractString)::String
    k = strip(String(key))
    isempty(k) && throw(ArgumentError("Report key cannot be empty"))
    occursin(r"[\s\{\}\\%#&$]", k) &&
        throw(ArgumentError("Report key '$k' must not contain whitespace or any of { } \\ % # & \$"))
    return k
end

function _slugify(s::AbstractString)::String
    s1 = lowercase(strip(String(s)))
    s2 = replace(s1, "×" => "_x_", ":" => "_", "*" => "_x_", "&" => "_x_", "/" => "_per_")
    s3 = replace(s2, r"[^a-z0-9_.-]+" => "_")
    return strip(replace(s3, r"_+" => "_"), '_')
end

function _put_entry!(store::ReportStore, key::AbstractString, entry::ReportEntry)::ReportEntry
    k = _validate_key(key)
    e = isnothing(entry.source) ? _with_source(entry, store.source) : entry
    if store.warn_overwrite && haskey(store.entries, k)
        prev = store.entries[k]
        if !isnothing(prev.source) && !isnothing(e.source) && prev.source != e.source
            @warn "ReportFun: key '$k' was previously recorded by source \"$(prev.source)\" and is being overwritten by \"$(e.source)\""
        end
    end
    store.entries[k] = e
    delete!(store.deleted, k)
    delete!(store.dropped, k)
    push!(store.recorded, k)
    return e
end

function _put_table!(store::ReportStore, table::ReportTable)::ReportTable
    name = _validate_key(table.name)
    t = name == table.name ? table : _with_name(table, name)
    t = isnothing(t.source) ? _with_source(t, store.source) : t
    if store.warn_overwrite && haskey(store.tables, t.name)
        prev = store.tables[t.name]
        if !isnothing(prev.source) && !isnothing(t.source) && prev.source != t.source
            @warn "ReportFun: table '$(t.name)' was previously recorded by source \"$(prev.source)\" and is being overwritten by \"$(t.source)\""
        end
    end
    store.tables[t.name] = t
    delete!(store.deleted, "table:" * t.name)
    delete!(store.dropped, "table:" * t.name)
    push!(store.recorded, "table:" * t.name)
    return t
end

"""
    delete!(store::ReportStore, key::AbstractString)

Remove an entry so it is also removed from `stats.json` on the next [`save!`](@ref).
"""
function Base.delete!(store::ReportStore, key::AbstractString)
    k = String(key)
    delete!(store.entries, k)
    delete!(store.recorded, k)
    push!(store.deleted, k)
    return store
end

"""
    delete_source!(store::ReportStore, source::AbstractString)

Remove all entries and tables recorded by `source` (also from disk on the next [`save!`](@ref)).
"""
function delete_source!(store::ReportStore, source::AbstractString)
    src = String(source)
    for (k, e) in collect(store.entries)
        e.source == src && delete!(store, k)
    end
    for (k, t) in collect(store.tables)
        if t.source == src
            delete!(store.tables, k)
            delete!(store.recorded, "table:" * k)
            push!(store.deleted, "table:" * k)
        end
    end
    return store
end

Base.haskey(store::ReportStore, key::AbstractString) = !isnothing(_resolve_key(store, String(key), store.style, :text))
Base.keys(store::ReportStore) = keys(store.entries)
Base.length(store::ReportStore) = length(store.entries)
Base.getindex(store::ReportStore, key::AbstractString) = report(store, key)

function _resolve_key(store::ReportStore, k::String, style::AbstractReportStyle, target::Symbol)::Union{String,Nothing}
    haskey(store.entries, k) && return render_entry_map(store.entries[k], style; target = target)[""]
    # Longest parent entry prefix for automatic sub-keys ("exp1.cond.F" → entry "exp1.cond", sub-key "F")
    dot_idx = findlast(==('.'), k)
    while !isnothing(dot_idx) && dot_idx > 1
        parent = k[1:(dot_idx - 1)]
        if haskey(store.entries, parent)
            rmap = render_entry_map(store.entries[parent], style; target = target)
            sub = k[(dot_idx + 1):end]
            haskey(rmap, sub) && return rmap[sub]
        end
        dot_idx = findprev(==('.'), k, dot_idx - 1)
    end
    return nothing
end

"""
    rendered_flat_map(store::ReportStore; style = store.style) -> OrderedDict

Every key and automatic sub-key mapped to its rendered string for each target
(`latex`, `markdown`, `html`, `typst`, `text`). This is what `stats.rendered.json` contains.
"""
function rendered_flat_map(store::ReportStore; style::AbstractReportStyle = store.style)
    flat = OrderedDict{String,OrderedDict{String,String}}()
    for k in sort!(collect(keys(store.entries)))
        entry = store.entries[k]
        maps = Dict(t => render_entry_map(entry, style; target = t) for t in VALID_TARGETS)
        for sub in keys(maps[:text])
            full_k = isempty(sub) ? k : "$(k).$(sub)"
            # An explicitly recorded entry always wins over another entry's sub-key
            (!isempty(sub) && haskey(store.entries, full_k)) && continue
            flat[full_k] = OrderedDict(string(t) => maps[t][sub] for t in VALID_TARGETS)
        end
    end
    return flat
end

# ── JSON encoding (non-finite floats are tagged because JSON has no NaN/Inf) ────────────

function _enc(x)
    if x isa AbstractFloat
        isnan(x) && return OrderedDict("__float__" => "NaN")
        isinf(x) && return OrderedDict("__float__" => x > 0 ? "Inf" : "-Inf")
        return Float64(x)
    elseif x isa ReportRef
        return OrderedDict{String,Any}("__ref__" => x.key)
    elseif x isa Sym
        d = OrderedDict{String,Any}("__sym__" => string(x.name))
        isnothing(x.df) || (d["df"] = _enc(x.df))
        return d
    elseif x isa RichText
        return OrderedDict{String,Any}("__rich__" => Any[_enc(p) for p in x.parts])
    elseif x isa RawTarget
        return OrderedDict{String,Any}("__raw__" => OrderedDict{String,Any}(string(k) => v for (k, v) in x.targets))
    elseif x isa AbstractDict
        return OrderedDict{String,Any}(string(k) => _enc(v) for (k, v) in x)
    elseif x isa NamedTuple
        return OrderedDict{String,Any}(string(k) => _enc(v) for (k, v) in pairs(x))
    elseif x isa Union{AbstractVector,Tuple}
        return Any[_enc(v) for v in x]
    elseif x isa Symbol
        return string(x)
    end
    return x
end

function _dec(x)
    if x isa AbstractDict
        if length(x) == 1 && haskey(x, "__float__")
            s = x["__float__"]
            return s == "NaN" ? NaN : (s == "Inf" ? Inf : -Inf)
        elseif length(x) == 1 && haskey(x, "__ref__")
            return ReportRef(string(x["__ref__"]))
        elseif haskey(x, "__sym__") && (length(x) == 1 || (length(x) == 2 && haskey(x, "df")))
            return Sym(Symbol(x["__sym__"]), haskey(x, "df") ? _dec(x["df"]) : nothing)
        elseif length(x) == 1 && haskey(x, "__rich__")
            return RichText(Any[_dec(p) for p in x["__rich__"]])
        elseif length(x) == 1 && haskey(x, "__raw__")
            return RawTarget(OrderedDict{Symbol,String}(Symbol(k) => string(v) for (k, v) in x["__raw__"]))
        end
        return OrderedDict{String,Any}(string(k) => _dec(v) for (k, v) in x)
    elseif x isa AbstractVector
        return Any[_dec(v) for v in x]
    end
    return x
end

function _entry_to_dict(e::ReportEntry)
    d = OrderedDict{String,Any}("kind" => string(e.kind), "raw" => _enc(e.raw), "meta" => _enc(e.meta))
    isnothing(e.source) || (d["source"] = e.source)
    return d
end

function _dict_to_entry(d)::ReportEntry
    raw = _dec(get(d, "raw", Dict{String,Any}()))
    meta = _dec(get(d, "meta", Dict{String,Any}()))
    src = isnothing(get(d, "source", nothing)) ? nothing : string(d["source"])
    return ReportEntry(Symbol(d["kind"]), raw, meta, src)
end

function _table_to_dict(tbl::ReportTable)
    rows = Any[]
    for r in tbl.rows
        if r isa TableGroupRow
            push!(rows, OrderedDict("type" => "group", "label" => _enc(r.label), "add_space" => r.add_space))
        else
            cells = Any[(ismissing(c) || isnothing(c)) ? nothing : _enc(c) for c in r]
            push!(rows, OrderedDict("type" => "row", "cells" => cells))
        end
    end
    d = OrderedDict{String,Any}(
        "name" => tbl.name,
        "headers" => Any[_enc(h) for h in tbl.headers],
        "subheaders" => isnothing(tbl.subheaders) ? nothing : Any[_enc(h) for h in tbl.subheaders],
        "align" => string.(tbl.align),
        "rows" => rows,
        "indent_rows" => tbl.indent_rows,
        "caption" => _enc(tbl.caption),
        "label" => tbl.label,
        "note" => _enc(tbl.note),
        "note_macro" => string(tbl.note_macro),
    )
    isnothing(tbl.source) || (d["source"] = tbl.source)
    if tbl.latex_options != LatexTableOptions()
        lo = tbl.latex_options
        d["latex_options"] = OrderedDict{String,Any}(
            "floating" => lo.floating,
            "only_contents" => lo.only_contents,
            "environment" => string(lo.environment),
            "two_column" => lo.two_column,
            "landscape" => lo.landscape,
            "placement" => lo.placement,
            "font_size" => lo.font_size,
        )
    end
    if !isempty(tbl.spanners)
        d["spanners"] = Any[
            OrderedDict{String,Any}("label" => _enc(first(sp)), "cols" => Any[first(last(sp)), last(last(sp))])
            for sp in tbl.spanners
        ]
    end
    return d
end

function _dict_to_latex_options(d)::LatexTableOptions
    isnothing(d) && return LatexTableOptions()
    fs = get(d, "font_size", "footnotesize")
    return _validate_latex_options(LatexTableOptions(
        floating = Bool(get(d, "floating", true)),
        only_contents = Bool(get(d, "only_contents", false)),
        environment = Symbol(get(d, "environment", "tabular")),
        two_column = Bool(get(d, "two_column", false)),
        landscape = Bool(get(d, "landscape", false)),
        placement = String(get(d, "placement", "htbp")),
        font_size = isnothing(fs) ? nothing : String(fs),
    ))
end

function _dict_to_spanners(v)::Vector{Pair{TableText,UnitRange{Int}}}
    isnothing(v) && return Pair{TableText,UnitRange{Int}}[]
    return Pair{TableText,UnitRange{Int}}[
        _norm_text(_dec(sp["label"])) => (Int(sp["cols"][1]):Int(sp["cols"][2]))
        for sp in v
    ]
end

function _dict_to_table(d)::ReportTable
    rows = Any[]
    for r in d["rows"]
        if get(r, "type", "row") == "group"
            push!(rows, TableGroupRow(_dec(r["label"]); add_space = Bool(get(r, "add_space", true))))
        else
            push!(rows, Any[_dec(c) for c in r["cells"]])
        end
    end
    hdrs = TableText[_norm_text(_dec(x)) for x in d["headers"]]
    subh = isnothing(get(d, "subheaders", nothing)) ? nothing : TableText[_norm_text(_dec(x)) for x in d["subheaders"]]
    src = isnothing(get(d, "source", nothing)) ? nothing : string(d["source"])
    lopts = _dict_to_latex_options(get(d, "latex_options", nothing))
    spans = _dict_to_spanners(get(d, "spanners", nothing))
    return ReportTable(
        string(d["name"]), hdrs, subh,
        Symbol[Symbol(x) for x in d["align"]], rows,
        Bool[Bool(x) for x in get(d, "indent_rows", fill(false, length(rows)))],
        _norm_text(_dec(get(d, "caption", ""))),
        string(get(d, "label", "")),
        _norm_text(_dec(get(d, "note", ""))),
        Symbol(get(d, "note_macro", "tablenotes")), src, lopts, spans,
    )
end

function _read_raw_file(path::AbstractString)
    raw = JSON.parse(read(path, String))
    entries = OrderedDict{String,ReportEntry}()
    for (k, v) in get(raw, "entries", Dict())
        entries[string(k)] = _dict_to_entry(v)
    end
    tables = OrderedDict{String,ReportTable}()
    for (k, v) in get(raw, "tables", Dict())
        tables[string(k)] = _dict_to_table(v)
    end
    meta = get(raw, "metadata", Dict())
    style = haskey(meta, "style") ? _style_from_dict(meta["style"]) : nothing
    hash = string(get(meta, "content_hash", ""))
    return (entries = entries, tables = tables, style = style, content_hash = hash)
end

"""
    rendered_path(json_path) -> String

Path of the generated rendered-strings file that accompanies `json_path`
(`"stats.json"` → `"stats.rendered.json"`).
"""
rendered_path(p::AbstractString) = endswith(p, ".json") ? p[1:(end - 5)] * ".rendered.json" : p * ".rendered.json"

function _write_atomic(path::AbstractString, payload)
    tmp = path * ".tmp." * string(getpid())
    open(tmp, "w") do io
        JSON.print(io, payload, 2)
        println(io)
    end
    mv(tmp, path; force = true)
end

function _merge_disk_for_save!(store::ReportStore, path::String; prune::Bool = true)
    disk = _read_raw_file(path)
    src = store.source
    written = isnothing(src) ? Set{String}() : _session_keys(path, src)
    removed = String[]
    drop(k, dsrc) = (k in store.deleted) ||
                    (prune && store.replace_source && !isnothing(src) && dsrc == src && (k in store.dropped) && !(k in written))

    # Disk is the source of truth for everything this store did not record itself
    # (another script may have updated those keys since this store was opened).
    merged = OrderedDict{String,ReportEntry}()
    for (k, e) in disk.entries
        k in store.recorded && continue
        drop(k, e.source) ? (k in store.deleted || push!(removed, k)) : (merged[k] = e)
    end
    for (k, e) in store.entries
        k in store.recorded && (merged[k] = e)
    end
    store.entries = merged

    merged_t = OrderedDict{String,ReportTable}()
    for (k, t) in disk.tables
        tk = "table:" * k
        tk in store.recorded && continue
        drop(tk, t.source) ? (tk in store.deleted || push!(removed, tk)) : (merged_t[k] = t)
    end
    for (k, t) in store.tables
        ("table:" * k) in store.recorded && (merged_t[k] = t)
    end
    store.tables = merged_t

    prune && empty!(store.dropped)
    isempty(removed) || @info "ReportFun: removed $(length(removed)) stale key(s) previously recorded by source \"$(src)\"" keys = removed
    return store
end

function _save_with_changed!(
    store::ReportStore,
    path::Union{AbstractString,Nothing} = store.path;
    style::AbstractReportStyle = store.style,
    merge_disk::Bool = true,
    prune::Bool = true,
)::Tuple{String,Bool}
    isnothing(path) && throw(ArgumentError("No output path specified for save!(store)"))
    out_path = abspath(String(path))
    store.path = out_path
    mkpath(dirname(out_path))
    changed = false

    mkpidlock(out_path * ".lock"; stale_age = 120) do
        old_hash = ""
        if isfile(out_path)
            merge_disk && _merge_disk_for_save!(store, out_path; prune = prune)
            old_hash = _read_raw_file(out_path).content_hash
        end

        core = OrderedDict{String,Any}(
            "metadata" => OrderedDict{String,Any}(
                "schema_version" => REPORTFUN_SCHEMA_VERSION,
                "style" => _style_to_dict(style),
            ),
            # Sorted keys keep the file byte-stable across runs and scripts (clean git diffs)
            "entries" => OrderedDict{String,Any}(k => _entry_to_dict(store.entries[k]) for k in sort!(collect(keys(store.entries)))),
            "tables" => OrderedDict{String,Any}(k => _table_to_dict(store.tables[k]) for k in sort!(collect(keys(store.tables)))),
        )
        version = string(something(pkgversion(@__MODULE__), "dev"))
        new_hash = bytes2hex(sha256(sprint(io -> JSON.print(io, core)) * version))
        rpath = rendered_path(out_path)

        if new_hash != old_hash || !isfile(rpath)
            changed = true
            core["metadata"]["content_hash"] = new_hash
            core["metadata"]["updated_at"] = Dates.format(Dates.now(Dates.UTC), Dates.dateformat"yyyy-mm-ddTHH:MM:SSZ")
            _write_atomic(out_path, core)

            tables_r = OrderedDict{String,Any}(
                k => OrderedDict(string(tg) => render_table(store.tables[k], store; style = style, target = tg, missing_ref = :placeholder) for tg in (:latex, :markdown, :typst, :html))
                for k in sort!(collect(keys(store.tables)))
            )
            rendered = OrderedDict{String,Any}(
                "content_hash" => new_hash,
                "entries" => rendered_flat_map(store; style = style),
                "tables" => tables_r,
            )
            _write_atomic(rpath, rendered)
        end
    end

    if !isnothing(store.source)
        lock(_SESSION_LOCK) do
            s = get!(_SESSION_WRITTEN, (out_path, store.source), Set{String}())
            for k in store.recorded
                if startswith(k, "table:")
                    tk = k[7:end]
                    haskey(store.tables, tk) && store.tables[tk].source == store.source && push!(s, k)
                elseif haskey(store.entries, k) && store.entries[k].source == store.source
                    push!(s, k)
                end
            end
        end
    end
    return (out_path, changed)
end

"""
    save!(store::ReportStore, path = store.path; style = store.style, merge_disk::Bool = true) -> String

Write `store` to `path` (raw full-precision results, style, and provenance) and the generated
`stats.rendered.json` used by Quarto and Typst. Concurrent saves are serialized with a lock file,
results from other sources are merged in, and nothing is rewritten when the content is unchanged
(so `stats.json` only shows up in `git diff` when a result actually changed).
"""
function save!(
    store::ReportStore,
    path::Union{AbstractString,Nothing} = store.path;
    style::AbstractReportStyle = store.style,
    merge_disk::Bool = true,
)::String
    return first(_save_with_changed!(store, path; style = style, merge_disk = merge_disk))
end

"""
    load_store(path::AbstractString; style = nothing, source = nothing) -> ReportStore

Load `stats.json` for reading or formatting. The style saved in the file (including all custom
settings) is restored unless `style` is given. Loading never removes entries.
"""
function load_store(
    path::AbstractString;
    style::Union{AbstractReportStyle,Nothing} = nothing,
    source::Union{AbstractString,Nothing} = nothing,
)::ReportStore
    isfile(path) || throw(ArgumentError("File not found: $path"))
    file_style = _read_raw_file(path).style
    resolved = something(style, file_style, APA7())
    return ReportStore(path; source = source, style = resolved, replace_source = false, autoload = true)
end

function Base.show(io::IO, store::ReportStore)
    p = isnothing(store.path) ? "in-memory" : store.path
    print(io, "ReportStore($p, style=:$(style_config(store.style).name), entries=$(length(store.entries)), tables=$(length(store.tables)))")
end

function Base.show(io::IO, ::MIME"text/plain", store::ReportStore)
    show(io, store)
    ks = sort!(collect(keys(store.entries)))
    tks = sort!(collect(keys(store.tables)))
    isempty(ks) && isempty(tks) && return
    pad = maximum(vcat([length(k) for k in ks], [length("table:" * k) for k in tks]))
    for k in ks
        println(io)
        print(io, "  ", rpad(k, pad), " => ", report(store, k; target = :text))
    end
    for k in tks
        t = store.tables[k]
        println(io)
        print(io, "  ", rpad("table:" * k, pad), " => $(length(t.rows))×$(length(t.headers)) table")
    end
end
