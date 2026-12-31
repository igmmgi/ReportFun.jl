module ReportFunStatsBaseExt

using ReportFun
using ReportFun: ReportStore
using StatsBase

_opt_real(x) = (ismissing(x) || isnothing(x)) ? nothing : x

"""
    report!(store, key, s::StatsBase.SummaryStats; unit = "", signed = false,
            digits = nothing, scale = 1.0, display = :auto) -> s

Record descriptive statistics from `StatsBase.summarystats(x)` (`mean`, `sd`, `median`, `q1`, `q3`,
`iqr`, `min`, `max`, and non-missing count `n = s.nobs - s.nmiss`).
"""
function ReportFun.report!(
    store::ReportStore,
    key::AbstractString,
    s::StatsBase.SummaryStats;
    unit::AbstractString = "",
    signed::Bool = false,
    digits::Union{Integer,Nothing} = nothing,
    scale::Real = 1.0,
    display::Symbol = :auto,
)
    q1 = _opt_real(s.q25)
    q3 = _opt_real(s.q75)
    iqr = (isnothing(q1) || isnothing(q3)) ? nothing : Float64(q3) - Float64(q1)
    n_valid = Int(s.nobs) - Int(s.nmiss)
    ReportFun._record_descriptives!(
        store,
        key;
        mean = _opt_real(s.mean),
        sd = _opt_real(s.sd),
        median = _opt_real(s.median),
        q1 = q1,
        q3 = q3,
        iqr = iqr,
        min = _opt_real(s.min),
        max = _opt_real(s.max),
        n = n_valid,
        unit = unit,
        signed = signed,
        digits = digits,
        scale = scale,
        display = display,
    )
    return s
end

end # module ReportFunStatsBaseExt

