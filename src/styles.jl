"""
    AbstractReportStyle

Abstract supertype for all statistical reporting styles in `ReportFun`.
Built-in styles: [`APA7`](@ref), [`Nature`](@ref), [`AMA`](@ref), [`Lancet`](@ref),
[`IEEE`](@ref), and [`CustomStyle`](@ref).
"""
abstract type AbstractReportStyle end

"""
    CustomStyle(; kwargs...) <: AbstractReportStyle

Fully configurable statistical reporting style.

# Keyword Arguments
- `name::Symbol = :custom`: Style identifier recorded in metadata.
- `stat_digits::Int = 2`: Decimal places for test statistics (`t`, `F`, `z`, `χ²`) and regression parameters (`b`, `SE`).
- `desc_digits::Int = 2`: Default decimal places for descriptive statistics (`M`, `SD`, `SEM`, `Mdn`, `IQR`).
- `df_digits::Int = 2`: Decimal places for non-integer degrees of freedom (integer `df` always renders without decimals).
- `p_digits::Int = 3`: Decimal places for `p`-values.
- `p_min::Float64 = 0.001`: Threshold below which `p < p_min` is reported (when `p_exact = false`).
- `p_exact::Bool = false`: Report exact `p`-values (scientific notation below `p_scientific_below`) instead of `< p_min`.
- `p_scientific_below::Float64 = 1e-4`: Threshold for scientific notation when `p_exact = true`.
- `p_scientific_digits::Int = 2`: Mantissa decimals for scientific-notation `p`-values.
- `p_uppercase::Bool = false`: Render uppercase italic `P` instead of `p` (used by [`AMA`](@ref) and [`Lancet`](@ref)).
- `leading_zero_bounded::Bool = false`: Leading zero on quantities bounded within `[-1, 1]`
  (`p`, `r`, `ρ`, `η²`, `ω²`, `R²`, `ε`): `.54` (APA) vs `0.54`.
- `es_digits::Int = 2`: Decimal places for unbounded effect sizes (`d`, `dz`, `OR`, `BF`).
- `eta_digits::Int = 3`: Decimal places for variance-explained effect sizes (`η²ₚ`, `η²G`, `η²`, `ω²`, `R²`).
- `signed_effect_size::Bool = true`: Keep the sign of directional effect sizes (`d`, `dz`); `false` reports `|d|`.
- `ci_level::Float64 = 0.95`: Confidence level used for the CI label (`95% CI`).
- `ci_brackets::Tuple{String,String} = ("[", "]")`: CI brackets.
- `ci_sep::String = ", "`: Separator between CI bounds (e.g. `", "`, `" to "`, or `"; "`).
- `ci_prefix::Bool = true`: Include `"95% CI "` before bracketed intervals in composite strings.
- `ci_label::String = "CI"`: Confidence-interval label (e.g. `"CI"`, `"KI"`, or `"-KI"` for `"95%-KI"`).
- `ci_unit_position::Symbol = :inside`: Where to place units in CIs (`:inside` → `[1.99, 4.81 ms]`, `:outside` → `[1.99, 4.81] ms`, `:both` → `[1.99 ms, 4.81 ms]`).
- `plus_sign::Bool = false`: Prepend `+` to all positive numbers (per-entry `signed = true` also available).
- `thousands_sep::Bool = true`: Thousands separators for numbers `>= 1000` (`1,881`; `1{,}881` in LaTeX math).
- `decimal_mark::String = "."`: Decimal separator (`"."` or `","` for German/European localization).
- `thousands_mark::Union{String,Nothing} = nothing`: Explicit thousands separator (`nothing` defaults to `","` when `decimal_mark == "."` and `"."` when `decimal_mark == ","`).
- `note_label::String = "Note."`: Table footnote prefix (e.g. `"Note."` or `"Anmerkung."`).
- `micro_symbol::Symbol = :mu`: LaTeX micro prefix (`:mu` → `\\mu`, `:upgreek` → `\\upmu`, requires the `upgreek` package).
- `anova_effect_size::Symbol = :auto`: ANOVA effect size to report (`:auto`, `:etap2`, `:etag2`, `:eta2`, `:omega2`, `:none`).
- `sig_thresholds::Vector{Pair{Float64,String}}`: Thresholds for significance stars (`[0.001 => "***", 0.01 => "**", 0.05 => "*"]`).
- `sig_ns::String = ""`: Label used for non-significant values when formatting stars (e.g. `""` or `"ns"`).
- `bf_exact::Bool = true`: Format extreme Bayes factors in scientific notation (`true`) vs threshold clamping (`> 1,000` / `< 0.01`, `false`).
- `bf_scientific_above::Float64 = 1000.0`: Upper threshold for scientific notation / clamping on Bayes factors.
- `bf_scientific_below::Float64 = 0.01`: Lower threshold for scientific notation / clamping on Bayes factors.
- `bf_scientific_digits::Int = 2`: Mantissa decimals for scientific-notation Bayes factors.
"""
Base.@kwdef struct CustomStyle <: AbstractReportStyle
    name::Symbol = :custom
    stat_digits::Int = 2
    desc_digits::Int = 2
    df_digits::Int = 2
    p_digits::Int = 3
    p_min::Float64 = 0.001
    p_exact::Bool = false
    p_scientific_below::Float64 = 1e-4
    p_scientific_digits::Int = 2
    p_uppercase::Bool = false
    leading_zero_bounded::Bool = false
    es_digits::Int = 2
    eta_digits::Int = 3
    signed_effect_size::Bool = true
    ci_level::Float64 = 0.95
    ci_brackets::Tuple{String,String} = ("[", "]")
    ci_sep::String = ", "
    ci_prefix::Bool = true
    ci_label::String = "CI"
    ci_unit_position::Symbol = :inside
    plus_sign::Bool = false
    thousands_sep::Bool = true
    decimal_mark::String = "."
    thousands_mark::Union{String,Nothing} = nothing
    note_label::String = "Note."
    micro_symbol::Symbol = :mu
    anova_effect_size::Symbol = :auto
    sig_thresholds::Vector{Pair{Float64,String}} = Pair{Float64,String}[0.001 => "***", 0.01 => "**", 0.05 => "*"]
    sig_ns::String = ""
    bf_exact::Bool = true
    bf_scientific_above::Float64 = 1000.0
    bf_scientific_below::Float64 = 0.01
    bf_scientific_digits::Int = 2
end

Base.:(==)(a::CustomStyle, b::CustomStyle) = all(getfield(a, f) == getfield(b, f) for f in fieldnames(CustomStyle))
Base.:(==)(a::T, b::T) where {T<:AbstractReportStyle} = style_config(a) == style_config(b)

"""
    APA7(; kwargs...) <: AbstractReportStyle

APA 7th Edition style (default). No leading zero on bounded quantities (`p = .012`, `r = .45`,
`η²ₚ = .543`), 2 decimals for test statistics and `d`/`dz`, 3 decimals for `p` and `η²ₚ`.
Any [`CustomStyle`](@ref) keyword can be overridden, e.g. `APA7(micro_symbol = :upgreek)`.
"""
struct APA7 <: AbstractReportStyle
    config::CustomStyle
end
APA7(; kwargs...) = APA7(CustomStyle(; name = :apa7, kwargs...))

"""
    Nature(; kwargs...) <: AbstractReportStyle

Nature Portfolio style: leading zeros everywhere (`p = 0.048`, `r = 0.45`), exact `p`-values
(scientific notation below `1e-3`, e.g. `p = 2.40 × 10⁻⁵`), and 2 decimals for `η²`.
"""
struct Nature <: AbstractReportStyle
    config::CustomStyle
end
Nature(; kwargs...) = Nature(CustomStyle(;
    name = :nature,
    p_min = 1e-3,
    p_exact = true,
    p_scientific_below = 1e-3,
    leading_zero_bounded = true,
    eta_digits = 2,
    kwargs...,
))

"""
    AMA(; kwargs...) <: AbstractReportStyle

AMA Manual of Style (*JAMA* / clinical journals): uppercase italic `P`, no leading zero on
bounded quantities (`P = .012`, `P < .001`), 2 decimals for `η²`, and `(lo to hi)` CIs.
"""
struct AMA <: AbstractReportStyle
    config::CustomStyle
end
AMA(; kwargs...) = AMA(CustomStyle(;
    name = :ama,
    p_uppercase = true,
    leading_zero_bounded = false,
    eta_digits = 2,
    ci_brackets = ("(", ")"),
    ci_sep = " to ",
    kwargs...,
))

"""
    Lancet(; kwargs...) <: AbstractReportStyle

*The Lancet* / *BMJ* medical journal style: uppercase italic `P`, leading zeros everywhere
(`P = 0.012`, `P < 0.001`), 2 decimals for `η²`, and `(lo to hi)` CIs.
"""
struct Lancet <: AbstractReportStyle
    config::CustomStyle
end
Lancet(; kwargs...) = Lancet(CustomStyle(;
    name = :lancet,
    p_uppercase = true,
    leading_zero_bounded = true,
    eta_digits = 2,
    ci_brackets = ("(", ")"),
    ci_sep = " to ",
    kwargs...,
))

"""
    IEEE(; kwargs...) <: AbstractReportStyle

IEEE engineering / biomedical-engineering style: leading zeros everywhere (`p = 0.012`,
`p < 0.001`), 2 decimals for `η²`, and SI upright micro prefix (`micro_symbol = :upgreek`).
"""
struct IEEE <: AbstractReportStyle
    config::CustomStyle
end
IEEE(; kwargs...) = IEEE(CustomStyle(;
    name = :ieee,
    leading_zero_bounded = true,
    eta_digits = 2,
    micro_symbol = :upgreek,
    kwargs...,
))

"""
    style_config(style::AbstractReportStyle) -> CustomStyle

Return the resolved [`CustomStyle`](@ref) configuration for `style`.
"""
style_config(s::CustomStyle) = s
style_config(s::AbstractReportStyle) = s.config

# ── Full style (de)serialization so custom settings survive a save/load round trip ─────────

const _STYLE_CONSTRUCTORS = Dict{String,Any}(
    "APA7" => APA7,
    "Nature" => Nature,
    "AMA" => AMA,
    "Lancet" => Lancet,
    "IEEE" => IEEE,
)

function _style_to_dict(style::AbstractReportStyle)
    cfg = style_config(style)
    conf = OrderedDict{String,Any}()
    for f in fieldnames(CustomStyle)
        v = getfield(cfg, f)
        conf[string(f)] = if v isa Symbol
            string(v)
        elseif v isa Tuple
            collect(v)
        elseif v isa Vector{Pair{Float64,String}}
            Any[Any[first(pr), last(pr)] for pr in v]
        else
            v
        end
    end
    return OrderedDict{String,Any}("type" => string(nameof(typeof(style))), "config" => conf)
end

function _parse_sig_thresholds(v)::Vector{Pair{Float64,String}}
    out = Pair{Float64,String}[]
    for item in v
        if item isa Pair
            push!(out, Float64(first(item)) => String(last(item)))
        elseif item isa AbstractDict
            push!(out, Float64(item["p"]) => String(item["sym"]))
        else
            push!(out, Float64(item[1]) => String(item[2]))
        end
    end
    return out
end

function _style_kwargs_from_dict(conf::AbstractDict)::Dict{Symbol,Any}
    kw = Dict{Symbol,Any}()
    for f in fieldnames(CustomStyle)
        k = string(f)
        haskey(conf, k) || continue
        T = fieldtype(CustomStyle, f)
        v = conf[k]
        kw[f] = if T === Symbol
            Symbol(v)
        elseif T === Tuple{String,String}
            (String(v[1]), String(v[2]))
        elseif T === Vector{Pair{Float64,String}}
            _parse_sig_thresholds(v)
        elseif T === Union{String,Nothing}
            isnothing(v) ? nothing : String(v)
        elseif T === Float64
            Float64(v)
        elseif T === Int
            Int(v)
        elseif T === Bool
            Bool(v)
        else
            String(v)
        end
    end
    return kw
end

function _style_from_dict(d)::AbstractReportStyle
    kw = _style_kwargs_from_dict(get(d, "config", Dict{String,Any}()))
    cfg = CustomStyle(; kw...)
    ctor = get(_STYLE_CONSTRUCTORS, get(d, "type", "CustomStyle"), nothing)
    return isnothing(ctor) ? cfg : ctor(cfg)
end

function _style_from_name(name::AbstractString, opts::AbstractDict = Dict{String,Any}())
    kw = _style_kwargs_from_dict(opts)
    sym = Symbol(lowercase(strip(String(name))))
    sym === :apa7 && return APA7(; kw...)
    sym === :nature && return Nature(; kw...)
    sym === :ama && return AMA(; kw...)
    sym === :lancet && return Lancet(; kw...)
    sym === :ieee && return IEEE(; kw...)
    return CustomStyle(; name = sym, kw...)
end
