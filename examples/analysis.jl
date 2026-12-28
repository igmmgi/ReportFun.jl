# Congruency sequence effect: 2 (previous trial) × 2 (current trial) within-subjects design.
# Uses the example dataset bundled with AnovaFun.jl (30 participants).
#
# Run from this folder with:  julia --project=. analysis.jl
# Results are written to manuscript/stats.json (+ stats.tex, rep.typ, and the Quarto extension),
# as configured in ReportFun.toml.

using ReportFun, AnovaFun, CSV, DataFrames, Statistics

data = CSV.read(AnovaFun.ExampleData, DataFrame)

@report n_subj = length(unique(data.Subject))

# 2 × 2 repeated-measures ANOVA
aov = anova(data, :RT, :Subject; within = [:PreviousCongruency, :CurrentCongruency]) |> report!("aov")

# Simple effects of current congruency (records ce.congruent and ce.incongruent)
pw = pairwise(emmeans(aov); simple = :CurrentCongruency) |> report!("ce"; unit = "ms", digits = 1)

# Table 1: cell means
cells = combine(groupby(data, [:PreviousCongruency, :CurrentCongruency]), :RT => mean => :M, :RT => std => :SD)
cells |> report!("cell_means";
    headers = ["Previous trial", "Current trial", :M, :SD],
    align = [:l, :l, :r, :r],
    digits = 1,
    caption = "Mean Reaction Times (ms) by Condition",
    label = "tbl-means",
)

# Table 2: ANOVA summary, built from the recorded entries
effects = [
    ("Previous trial", "aov.previouscongruency"),
    ("Current trial", "aov.currentcongruency"),
    ("Previous × Current", "aov.previouscongruency_x_currentcongruency"),
]
report!("anova", ReportTable(
    ["Effect", :F => (1, 29), :p, :etap2],
    [[name, ReportRef("$k.F"), ReportRef("$k.p"), ReportRef("$k.es")] for (name, k) in effects];
    caption = "Repeated-Measures ANOVA on Reaction Times",
    note = ("Effect sizes are partial ", :etap2, "."),
    label = "tbl-anova",
))
