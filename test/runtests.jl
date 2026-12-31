using Test
using Aqua
using ReportFun
using DataFrames
using Random
using OrderedCollections: OrderedDict
using JSON
using AnovaFun
using GLM
using StatsModels
using MixedModels
using HypothesisTests
import StatsBase

const HAS_PDFLATEX = !isnothing(Sys.which("pdflatex"))
const HAS_QUARTO = !isnothing(Sys.which("quarto"))
const HAS_PDFTOTEXT = !isnothing(Sys.which("pdftotext"))
const HAS_UNZIP = !isnothing(Sys.which("unzip"))

pdf_text(path) = read(`pdftotext -layout $path -`, String)

@testset "ReportFun.jl" begin

    @testset "Aqua & minimal export surface" begin
        Aqua.test_all(ReportFun; ambiguities = false)
        exported = filter(s -> s !== :ReportFun && Base.isexported(ReportFun, s), names(ReportFun))
        @test Set(exported) == Set([
            :report!, :report, Symbol("@report"), :report_to, :report_prefix,
            :ReportTable, :ReportRef, :TableGroupRow, :render_table,
            :APA7, :Nature, :AMA, :Lancet, :IEEE, :CustomStyle,
            :flatten_latex, :flatten_typst, :flatten_quarto,
            :check_manuscript, :render_project, :diff_store, :format_p,
        ])
        @static if VERSION >= v"1.11"
            @test Base.ispublic(ReportFun, :ReportStore) && !Base.isexported(ReportFun, :ReportStore)
            @test Base.ispublic(ReportFun, :export_latex) && !Base.isexported(ReportFun, :export_latex)
            @test Base.ispublic(ReportFun, :report_batch) && !Base.isexported(ReportFun, :report_batch)
            @test Base.ispublic(ReportFun, :LatexTableOptions) && !Base.isexported(ReportFun, :LatexTableOptions)
            @test Base.ispublic(ReportFun, :ManuscriptAudit) && !Base.isexported(ReportFun, :ManuscriptAudit)
            @test Base.ispublic(ReportFun, :StoreDiff) && !Base.isexported(ReportFun, :StoreDiff)
            @test Base.ispublic(ReportFun, :fmt_stars) && !Base.isexported(ReportFun, :fmt_stars)
            @test Base.ispublic(ReportFun, :fmt_bf) && !Base.isexported(ReportFun, :fmt_bf)
            @test Base.ispublic(ReportFun, :format_num) && !Base.isexported(ReportFun, :format_num)
            @test Base.ispublic(ReportFun, :format_ci) && !Base.isexported(ReportFun, :format_ci)
            @test Base.ispublic(ReportFun, :format_stat) && !Base.isexported(ReportFun, :format_stat)
        end
    end

    @testset "Styles & single rounding" begin
        ReportFun.reset_session!()
        apa, nat = APA7(), Nature()
        cust = CustomStyle(leading_zero_bounded = true, signed_effect_size = false)

        @test format_p(0.0002, apa; target = :latex) == "\$p < .001\$"
        @test format_p(0.0481, apa; target = :latex) == "\$p = .048\$"
        @test format_p(0.9999, apa; target = :latex) == "\$p > .999\$"
        @test format_p(0.0481, nat; target = :latex) == "\$p = 0.048\$"
        @test format_p(0.0002, nat; target = :latex) == "\$p = 2.00 \\times 10^{-4}\$"   # never rounds to 0.000
        @test format_p(2.4e-5, nat; target = :latex) == "\$p = 2.40 \\times 10^{-5}\$"
        @test format_p(0.03, apa; target = :html) == "<i>p</i> = .030"

        # AMA, Lancet, IEEE styles & upright "to" CI separator + uppercase P in tables
        @test format_p(0.0002, AMA(); target = :latex) == "\$P < .001\$"
        @test format_p(0.012, AMA(); target = :markdown) == "*P* = .012"
        @test format_p(0.0002, Lancet(); target = :latex) == "\$P < 0.001\$"
        @test format_p(0.012, Lancet(); target = :html) == "<i>P</i> = 0.012"
        @test format_p(0.012, IEEE(); target = :latex) == "\$p = 0.012\$"

        st_med = ReportFun.ReportStore(; style = Lancet())
        report!(st_med, "or_est"; b = 1.128, se = 0.225, z = 5.018, p = 5.2e-7, ci = (0.687, 1.569), odds_ratio = true, show_or = true)
        @test report(st_med, "or_est.or_str"; target = :latex) == "\$\\text{OR} = 3.09\$, 95\\% CI \$(1.99\\text{ to }4.80)\$"
        @test report(st_med, "or_est.or_str"; target = :typst) == "\$upright(\"OR\") = 3.09\$, 95% CI \$(1.99 \" to \" 4.80)\$"
        @test report(st_med, "or_est.or_str"; target = :text) == "OR = 3.09, 95% CI (1.99 to 4.80)"
        report!(st_med, "tbl_p", ReportTable(["Effect", :p], [["A", ReportRef("or_est.p")]]))
        @test occursin("\\multicolumn{1}{c}{\$P\$}", render_table(st_med, "tbl_p"; target = :latex))
        @test occursin("[\$P\$]", render_table(st_med, "tbl_p"; target = :typst))

        st_ieee = ReportFun.ReportStore(; style = IEEE())
        report!(st_ieee, "amp"; mean = 1.94, unit = "uV")
        @test report(st_ieee, "amp"; target = :latex) == "\$M = 1.94\\,\\upmu\\text{V}\$"

        # String scalar escaping (with raw = true opt-out)
        st_str = ReportFun.ReportStore()
        report!(st_str, "lbl", "Condition × Dose (50%)")
        report!(st_str, "raw_lbl", "\\textbf{Raw}"; raw = true)
        @test report(st_str, "lbl"; target = :latex) == "Condition \$\\times\$ Dose (50\\%)"
        @test report(st_str, "lbl"; target = :typst) == "Condition × Dose (50%)"
        @test report(st_str, "raw_lbl"; target = :latex) == "\\textbf{Raw}"

        st = ReportFun.ReportStore(; style = apa)
        @test report!(st, "near_zero", -0.0001; digits = 2, signed = true) == -0.0001
        report!(st, "neg_rounds_to_zero", -0.004; digits = 2)
        @test report(st, "near_zero") == "0.00"
        @test report(st, "neg_rounds_to_zero") == "0.00"

        nt_t = (; df = 46, t = -6.11, p = 1.9e-7, dz = 0.89)
        @test (nt_t |> report!(st, "neg_t")) === nt_t
        @test report(st, "neg_t"; target = :latex) == "\$t(46) = -6.11\$, \$p < .001\$, \$d_{z} = -0.89\$"
        @test report(st, "neg_t"; style = cust, target = :latex) == "\$t(46) = -6.11\$, \$p < 0.001\$, \$d_{z} = 0.89\$"
        @test report(st, "neg_t.t"; target = :latex) == "\$-6.11\$"
        @test report(st, "neg_t.p"; target = :latex) == "\$< .001\$"
        @test report(st, "neg_t.es"; target = :latex) == "\$-0.89\$"
        @test report(st, "neg_t"; target = :markdown) == "*t*(46) = −6.11, *p* < .001, \$d_{z}\$ = −0.89"

        # Bounded ε follows the leading-zero rule; corrected df keep decimals
        report!(st, "gg"; F = 3.2, df = (1.42, 65.3), p = 0.06, etap2 = 0.065, epsilon = 0.71)
        @test report(st, "gg"; target = :latex) ==
              "\$F(1.42, 65.30) = 3.20\$, \$p = .060\$, \$\\eta_{p}^{2} = .065\$, \$\\varepsilon = .71\$"

        # Thousands separator is math-safe in LaTeX
        report!(st, "chi"; chisq = 8.412, df = 2, p = 0.0149, n = 1234)
        @test report(st, "chi"; target = :latex) == "\$\\chi^{2}(2, N = 1{,}234) = 8.41\$, \$p = .015\$"

        # Typst units get a thin space
        report!(st, "amp"; mean = 1.2, unit = "uV")
        @test report(st, "amp"; target = :typst) == "\$M = 1.20 thin \"μV\"\$"
    end

    @testset "Unified report!, @report, prefix, batch & REPL fallback" begin
        ReportFun.reset_session!()
        # In-memory fallback works with zero setup
        x = 47 |> report!("n_subj")
        @test x == 47
        @test report("n_subj") == "47"

        @report "pi_val" pv = 3.14159 digits = 3
        @test pv == 3.14159
        @test report("pi_val") == "3.142"

        @report auto_var = 12
        @test auto_var == 12
        @test report("auto_var") == "12"

        existing_val = 99
        @report existing_val
        @test report("existing_val") == "99"

        @report("inline_p"; p = 0.004)
        @test report("inline_p"; target = :latex) == "\$p = .004\$"

        # Prefix & scoped prefix (entries and tables)
        report_prefix("exp1")
        report!("cond"; F = 10.0, df = (1, 20), p = 0.005)
        report!("t_pref", ReportTable(["A"], [[1]]))
        @test report("exp1.cond"; target = :text) == "F(1, 20) = 10.00, p = .005"
        @test report("cond"; target = :text) == "F(1, 20) = 10.00, p = .005"
        @test occursin("| A |", render_table("t_pref"; target = :markdown))
        @test occursin("| A |", render_table("exp1.t_pref"; target = :markdown))
        report_prefix("sub") do
            report!("k", 5)
        end
        @test report("sub.k") == "5"
        @test report_prefix() == ""

        # Plain-text REPL show of active store lists entries
        shown = sprint(show, MIME("text/plain"), report())
        @test occursin("exp1.cond", shown) && occursin("F(1, 20) = 10.00", shown)

        # Typo in keyword throws MethodError instead of silently ignoring
        @test_throws MethodError report!("bad"; F = 5.0, df = (1, 20), p = 0.03, etpa2 = 0.1)
        @test_throws ArgumentError report!("bad_nt", (foo = 1, bar = 2))
        @test_throws ArgumentError report!("bad table name", ReportTable(["A"], [[1]]))
        ReportFun.reset_session!()
    end

    @testset "ReportFun.toml auto-discovery across scripts" begin
        ReportFun.reset_session!()
        mktempdir() do dir
            write(joinpath(dir, "ReportFun.toml"), """
            store = "manuscript/stats.json"
            style = "APA7"
            latex = "manuscript/stats.tex"
            tables_dir = "manuscript/tables"
            typst = "manuscript/rep.typ"

            [style_options]
            micro_symbol = "upgreek"
            """)
            mkpath(joinpath(dir, "scripts"))
            s1 = joinpath(dir, "scripts", "01_beh.jl")
            s2 = joinpath(dir, "scripts", "02_erp.jl")
            write(s1, """
            using ReportFun
            report_prefix("beh")
            report!("con_gt_dis"; count = 34, total = 47)
            @report "n" n_sub = 47
            report_prefix()
            """)
            write(s2, """
            using ReportFun
            ReportFun.report_batch() do
                report!("erp.amp"; mean = 1.94, sd = 3.43, unit = "μV")
                report!("erp.bf"; bf01 = 6.29)
            end
            """)
            include(s1)
            include(s2)

            jpath = joinpath(dir, "manuscript", "stats.json")
            @test isfile(jpath)
            @test isfile(ReportFun.rendered_path(jpath))
            @test isfile(joinpath(dir, "manuscript", "stats.tex"))
            @test isfile(joinpath(dir, "manuscript", "rep.typ"))

            loaded = ReportFun.load_store(jpath)
            @test loaded.entries["beh.con_gt_dis"].source == "01_beh"
            @test loaded.entries["erp.amp"].source == "02_erp"
            @test report(loaded, "erp.amp"; target = :latex) ==
                  "\$M = 1.94\\,\\upmu\\text{V}\$, \$\\mathit{SD} = 3.43\\,\\upmu\\text{V}\$"
            @test occursin("beh.con_gt_dis", read(joinpath(dir, "manuscript", "stats.tex"), String))
            @test occursin("erp.bf", read(joinpath(dir, "manuscript", "stats.tex"), String))
        end
        ReportFun.reset_session!()
    end

    @testset "NaN / Inf & custom style survive save and load" begin
        mktempdir() do dir
            jpath = joinpath(dir, "stats.json")
            style = APA7(micro_symbol = :upgreek, leading_zero_bounded = true, ci_brackets = ("(", ")"))
            st = ReportFun.ReportStore(jpath; source = "nan_style", style = style)
            report!(st, "d"; mean = 1.5, sd = 0.4, ci = (NaN, NaN))
            report!(st, "t"; t = Inf, df = 10, p = 0.0, dz = NaN)
            report!(st, "na", NaN)
            report!(st, "r"; r = 0.45, p = 0.002, ci = (0.18, 0.66))
            report!(st, "m"; mean = 1.2, unit = "uV")
            ReportFun.save!(st)

            @test isfile(ReportFun.rendered_path(jpath))
            JSON.parse(read(jpath, String))
            s2 = ReportFun.load_store(jpath)
            @test s2.style isa APA7
            @test ReportFun.style_config(s2.style) == ReportFun.style_config(style)
            @test isnan(s2.entries["na"].raw["value"])
            @test isinf(s2.entries["t"].raw["t"])
            @test report(s2, "d"; target = :latex) == "\$M = 1.50\$, \$\\mathit{SD} = 0.40\$"
            @test report(s2, "t"; target = :latex) == "\$t(10) = \\infty\$, \$p < 0.001\$"
            @test report(s2, "na"; target = :text) == "NA"
            @test report(s2, "r.ci"; target = :latex) == "\$(0.18, 0.66)\$"
            @test report(s2, "m"; target = :latex) == "\$M = 1.20\\,\\upmu\\text{V}\$"
        end
    end

    @testset "Multi-script merging, stale keys, sessions, stable files" begin
        ReportFun.reset_session!()
        mktempdir() do dir
            jpath = joinpath(dir, "stats.json")

            report_to(jpath; source = "01_beh")
            report!("beh.con_gt_dis"; count = 34, total = 47)
            report!("beh.stale_key", 123)

            report_to(jpath; source = "02_models")
            report!("model.int_bf"; bf01 = 6.29)

            s_mid = ReportFun.load_store(jpath)
            @test all(k -> haskey(s_mid, k), ("beh.con_gt_dis", "beh.stale_key", "model.int_bf"))

            # Another report_to for 01_beh in the same session keeps earlier keys
            report_to(jpath; source = "01_beh")
            report!("beh.extra", 1)
            @test haskey(ReportFun.load_store(jpath), "beh.stale_key")

            # Cross-script table referencing a key from 01_beh must survive a re-run of 01_beh
            # even when 01_beh records other keys BEFORE re-recording the referenced key!
            report_to(jpath; source = "03_tbl")
            report!("summary_tbl", ReportTable(["Metric", "Val"], [["Rate", ReportRef("beh.con_gt_dis")]]))

            # A fresh run of 01_beh (new session) defers stale-key pruning until report_flush(),
            # even when typst/quarto exports are configured alongside autosave
            ReportFun.reset_session!()
            report_to(jpath; source = "01_beh", replace_source = true,
                      typst = joinpath(dir, "rep.typ"), quarto = dir)
            report!("beh.first_key", 1)
            @test haskey(ReportFun.load_store(jpath), "beh.con_gt_dis")  # not prematurely dropped mid-run
            report!("beh.con_gt_dis"; count = 35, total = 47)
            ReportFun.report_flush()

            s_final = ReportFun.load_store(jpath)
            @test !haskey(s_final, "beh.stale_key")
            @test !haskey(s_final, "beh.extra")
            @test report(s_final, "beh.con_gt_dis"; target = :latex) == "35/47 (74.5\\%)"
            @test report(s_final, "model.int_bf"; target = :latex) == "\$\\mathit{BF}_{01} = 6.29\$"

            # If a cross-script table genuinely references a deleted key, save!/export_latex
            # warns & emits a placeholder instead of aborting, while direct render_table errors
            s_miss = ReportFun.load_store(jpath)
            delete!(s_miss, "beh.con_gt_dis")
            @test_throws KeyError render_table(s_miss, "summary_tbl"; target = :latex)
            @test occursin("??\\texttt{\\detokenize{beh.con_gt_dis}}??",
                           render_table(s_miss.tables["summary_tbl"], s_miss; target = :latex, missing_ref = :placeholder))
            ReportFun.save!(s_miss)
            @test isfile(ReportFun.export_latex(s_miss, joinpath(dir, "miss_tbl.tex")))
            # Restore beh.con_gt_dis with source = "01_beh" for subsequent assertions
            s_rest = ReportFun.ReportStore(jpath; source = "01_beh", replace_source = false)
            report!(s_rest, "beh.con_gt_dis"; count = 35, total = 47)
            ReportFun.save!(s_rest)

            # A store opened earlier must not overwrite newer results from another script
            stale_view = ReportFun.ReportStore(jpath; source = "03_tables")
            report_to(jpath; source = "02_models")
            report!("model.int_bf"; bf01 = 7.5)
            report!(stale_view, "tbl.n", 47)
            ReportFun.save!(stale_view)
            @test report(ReportFun.load_store(jpath), "model.int_bf") == "BF01 = 7.50"

            # Explicit deletion & delete_source! propagate to disk
            s_del = ReportFun.ReportStore(jpath; source = "03_tables")
            delete!(s_del, "tbl.n")
            ReportFun.save!(s_del)
            @test !haskey(ReportFun.load_store(jpath), "tbl.n")
            s_del2 = ReportFun.load_store(jpath)
            ReportFun.delete_source!(s_del2, "01_beh")
            ReportFun.save!(s_del2)
            @test !haskey(ReportFun.load_store(jpath), "beh.con_gt_dis")
            @test haskey(ReportFun.load_store(jpath), "model.int_bf")

            # Switching report_to flushes any dirty autosave=false session first
            report_to(jpath; source = "04_lazy", autosave = false)
            report!("lazy.k", 42)
            report_to(jpath; source = "05_next")
            @test report(ReportFun.load_store(jpath), "lazy.k") == "42"

            # Style round-trip for new built-in styles (Lancet, AMA, IEEE)
            for sty in (AMA(), Lancet(), IEEE())
                sp = joinpath(dir, "$(ReportFun.style_config(sty).name).json")
                s_sty = ReportFun.ReportStore(sp; source = "s", style = sty)
                report!(s_sty, "p"; p = 0.012)
                ReportFun.save!(s_sty)
                @test typeof(ReportFun.load_store(sp).style) == typeof(sty)
            end

            # Unchanged content → files are not rewritten (no timestamp churn in git)
            before = read(jpath, String)
            sleep(1.1)
            report_to(jpath; source = "02_models")
            report!("model.int_bf"; bf01 = 7.5)
            @test read(jpath, String) == before
        end
        ReportFun.reset_session!()
    end

    @testset "Keyword & NamedTuple inference" begin
        st = ReportFun.ReportStore(; style = APA7(micro_symbol = :upgreek))

        report!(st, "desc.conc"; mean = 1.9412, sd = 3.4289, n = 47, unit = "μM", signed = true)
        @test report(st, "desc.conc"; target = :latex) ==
              "\$M = +1.94\\,\\upmu\\text{M}\$, \$\\mathit{SD} = 3.43\\,\\upmu\\text{M}\$"
        @test report(st, "desc.conc.m_sd_cell"; target = :latex) == "\$+1.94\$ (3.43)"

        report!(st, "desc.acc"; mean = 91.702, unit = "%", digits = 1)
        @test report(st, "desc.acc"; target = :latex) == "\$M = 91.7\\%\$"

        report!(st, "desc.int_ci"; mean = -0.038, ci = (-0.831, 0.755), signed = true)
        @test report(st, "desc.int_ci"; target = :latex) == "\$M = -0.04\$, 95\\% CI \$[-0.83, +0.76]\$"
        @test report(st, "desc.int_ci.m_ci_cell"; target = :latex) == "\$-0.04\$ \$[-0.83, +0.76]\$"

        # Integer min/max preserve integer formatting in .range (float min/max use desc_digits)
        report!(st, "desc.age"; mean = 25.94, sd = 7.65, min = 18, max = 59)
        report!(st, "desc.flt"; mean = 1.5, sd = 0.5, min = 0.25, max = 3.75)
        @test report(st, "desc.age.range"; target = :latex) == "18--59"
        @test report(st, "desc.age.min") == "18" && report(st, "desc.age.max") == "59"
        @test report(st, "desc.flt.range"; target = :latex) == "0.25--3.75"

        st2 = ReportFun.ReportStore()
        report!(st2, "age"; range = (18, 34), unit = "years")
        report!(st2, "loo"; low = 0.361, high = 0.489, digits = 2, bounded = true)
        @test report(st2, "age"; target = :latex) == "18--34~years"
        @test report(st2, "loo"; target = :latex) == ".36--.49"

        report!(st2, "cor.pear"; r = 0.451, p = 0.0016, n = 47)
        report!(st2, "cor.spear"; rho = 0.612, p = 4.2e-6, df = 45)
        report!(st2, "cor.part"; r = 0.461, p = 0.0012, partial = true)
        @test report(st2, "cor.pear"; target = :latex) == "\$r = .45\$, \$p = .002\$"
        @test report(st2, "cor.spear"; target = :latex) == "\$\\rho(45) = .61\$, \$p < .001\$"
        @test report(st2, "cor.part"; target = :latex) == "partial \$r = .46\$, \$p = .001\$"

        nt = (contrast = "A vs B", log_or = 1.128, se = 0.225, z = 5.018, p = 5.2e-7,
              OR = 3.0895, OR_ci_low = 1.988, OR_ci_high = 4.808)
        @test (nt |> report!(st2, "glmm.pair"; show_or = true)) === nt
        @test report(st2, "glmm.pair"; target = :latex) ==
              "\$\\text{OR} = 3.09\$, 95\\% CI \$[1.99, 4.81]\$, \$b = 1.13\$, \$\\mathit{SE} = 0.23\$, \$z = 5.02\$, \$p < .001\$"

        report!(st2, "lo"; b = 1.128, se = 0.225, z = 5.018, p = 5.2e-7, ci = (0.687, 1.569), odds_ratio = true)
        @test report(st2, "lo.or_eq"; target = :latex) == "\$\\text{OR} = 3.09\$"
        @test report(st2, "lo.or_str"; target = :text) == "OR = 3.09, 95% CI [1.99, 4.80]"
        report!(st2, "ols"; b = -0.5, se = 0.2, t = -2.5, df = 30, p = 0.018, unit = "uV")
        @test report(st2, "ols"; target = :latex) ==
              "\$b = -0.50\\,\\mu\\text{V}\$, \$\\mathit{SE} = 0.20\$, \$t(30) = -2.50\$, \$p = .018\$"

        report!(st2, "tt"; t = 4.43, df = 46, p = 5.6e-5, dz = 0.65, diff = 12.8, ci = (7.0, 18.6),
                bf10 = 312.4, show_bf = true, orientation = :bf10, unit = "%", signed = true, digits = 1)
        @test report(st2, "tt"; target = :latex) == "\$t(46) = 4.43\$, \$p < .001\$, \$d_{z} = 0.65\$, \$\\mathit{BF}_{10} = 312.40\$"
        @test report(st2, "tt.diff"; target = :latex) == "\$+12.8\\%\$"
        @test report(st2, "tt.ci_str"; target = :text) == "95% CI [+7.0, +18.6%]"

        report!(st2, "prop"; count = 34, total = 47)
        @test report(st2, "prop"; target = :latex) == "34/47 (72.3\\%)"

        # Threshold-safe labelled p-values (p_min / p_adj / p_fwer) and the .p_rel sub-key
        report!(st2, "pm_small"; p_min = 0.0004)
        report!(st2, "pm_large"; p_min = 0.0816)
        report!(st2, "padj"; p = 0.012, label = :p_adj)
        report!(st2, "pfwer"; p_fwer = 0.049)
        @test report(st2, "pm_small"; target = :latex) == "\$p_{\\min} < .001\$"
        @test report(st2, "pm_large"; target = :latex) == "\$p_{\\min} = .082\$"
        @test report(st2, "padj"; target = :latex) == "\$p_{\\text{adj}} = .012\$"
        @test report(st2, "pfwer"; target = :text) == "p_FWER = .049"
        @test report(st2, "pm_small.p_rel"; target = :latex) == "\$< .001\$"
        @test report(st2, "pm_large.p_rel"; target = :latex) == "\$= .082\$"
        @test report(st2, "pm_large.p"; target = :latex) == ".082"
        @test report(st2, "tt.p_rel"; target = :latex) == "\$< .001\$"   # every p-bearing entry gets .p_rel
        @test format_p(0.0004; label = :p_min) == "p_min < .001"
        @test report(st2, "pm_small"; style = Lancet(), target = :text) == "p_min < 0.001"
        @test_throws ArgumentError report!(st2, "bad_p"; p_min = 0.01, label = :p_adj)

        # Symbol-inferred generic stats (including auto effect-size & extra symbols)
        report!(st2, "kw"; H = 8.41, df = 2, p = 0.015, epsilon2 = 0.12)
        @test report(st2, "kw"; target = :latex) == "\$H(2) = 8.41\$, \$p = .015\$, \$\\varepsilon^{2} = .120\$"
        report!(st2, "wsr"; W = 142, z = 2.41, p = 0.0159)
        @test report(st2, "wsr"; target = :latex) == "\$W = 142\$, \$z = 2.41\$, \$p = .016\$"
        report!(st2, "icc"; ICC = 0.823, ci = (0.712, 0.901))
        @test report(st2, "icc"; target = :latex) == "\$\\text{ICC} = 0.82\$, 95\\% CI \$[0.71, 0.90]\$"
        report!(st2, "welch"; F = 4.12, df = (2, 45.31), p = 0.023)
        @test report(st2, "welch"; target = :latex) == "\$F(2, 45.31) = 4.12\$, \$p = .023\$"
    end

    @testset "Extensibility: symbols and custom kinds" begin
        ReportFun.register_symbol!(:dprime; latex = "d'", typst = "d'", markdown = "*d*′", html = "<i>d</i>′", text = "d'")
        st = ReportFun.ReportStore()
        report!(st, "sdt"; dprime = 1.734)
        @test report(st, "sdt"; target = :latex) == "\$d' = 1.73\$"
        @test report(st, "sdt"; target = :markdown) == "*d*′ = 1.73"

        @eval function ReportFun.render_kind(::Val{:auc_test}, e::ReportFun.ReportEntry, ctx::ReportFun.RenderContext)
            v = ReportFun.fmt_num(ctx, e.raw["auc"]; digits = 2, bounded = true)
            return OrderedDict{String,String}("" => ReportFun.sym_eq(ctx, :AUC, v), "auc" => ReportFun.cell(ctx, v))
        end
        report!(st, "clf", ReportFun.ReportEntry(:auc_test, Dict("auc" => 0.873)))
        @test report(st, "clf"; target = :latex) == "\$\\text{AUC} = .87\$"
        @test report(st, "clf.auc"; target = :text) == ".87"
        report!(st, "bad", ReportFun.ReportEntry(:nope, Dict{String,Any}()))
        @test_throws ArgumentError report(st, "bad")
    end

    @testset "Extensions: AnovaFun, GLM, MixedModels, HypothesisTests (piped & direct)" begin
        rng = MersenneTwister(42)
        rows = NamedTuple[]
        for s in 1:20
            subj_b = 0.5 * randn(rng)
            for (ia, a) in enumerate(("Control", "Treatment")), (ib, b) in enumerate(("Low", "High"))
                y = (ia == 2 ? 1.7 : 0.0) + (ib == 1 ? 0.4 : 0.0) + subj_b + 0.8 * randn(rng)
                p_bin = 1.0 / (1.0 + exp(-(1.5 - 1.8 * (ia == 2) + 0.7 * (ib == 2) + subj_b)))
                push!(rows, (id = s, cond = a, dose = b, dv = y, resp = rand(rng) < p_bin))
            end
        end
        df = DataFrame(rows)
        st = ReportFun.ReportStore()

        aov = anova(df, :dv, :id; within = [:cond, :dose]) |>
              report!(st, "aov"; effect_map = Dict("cond" => "condition", "dose" => "dose", "cond × dose" => "interaction"))
        @test aov isa AnovaFun.AnovaResult
        @test haskey(st, "aov.condition.F") && haskey(st, "aov.condition.es")
        @test occursin("\\eta_{p}^{2}", report(st, "aov.condition"; target = :latex))
        report!(st, "aov.single", aov; effect = "cond")
        @test report(st, "aov.single.F") == report(st, "aov.condition.F")

        em = emmeans(aov) |> report!(st, "em.trt"; factor = "cond", level = "Treatment", signed = true)
        @test em isa AnovaFun.EmmeansResult
        @test occursin("95\\% CI", report(st, "em.trt"; target = :latex))
        pw = pairwise(em; simple = :cond) |> report!(st, "pw"; unit = "ms", digits = 1)
        @test pw isa AnovaFun.PairwiseResult
        @test haskey(st, "pw.low") && haskey(st, "pw.high")
        @test startswith(report(st, "pw.low"; target = :latex), "\$t(")
        report!(st, "pw.by_ctx", pw; context = "Low")
        @test report(st, "pw.by_ctx.t") == report(st, "pw.low.t")
        pw_all = pairwise(em) |> report!(st, "pw_all")
        @test haskey(st, "pw_all.control_low_vs_treatment_low")

        # AnovaFun paired_ttest & independent_ttest (NamedTuple outputs with unsigned dz/d)
        x_trt, x_ctl = df.dv[df.cond .== "Treatment"], df.dv[df.cond .== "Control"]
        pt_af = paired_ttest(x_ctl, x_trt) |> report!(st, "af.pt")
        @test pt_af isa NamedTuple
        @test occursin("d_{z} = -", report(st, "af.pt"; target = :latex))
        paired_ttest(x_ctl, x_trt) |> report!(st, "af.pt_abs"; sign_from_t = false)
        @test !occursin("d_{z} = -", report(st, "af.pt_abs"; target = :latex))
        independent_ttest(x_ctl, x_trt; var_equal = false) |> report!(st, "af.wt")
        @test occursin("\$d = -", report(st, "af.wt"; target = :latex))

        lm_fit = lm(@formula(dv ~ 1 + cond * dose), df) |> report!(st, "ols")
        @test haskey(st, "ols.r2") && haskey(st, "ols.cond_treatment.ci")
        @test startswith(report(st, "ols.r2"; target = :latex), "\$R^{2} = .")
        glm_fit = glm(@formula(resp ~ 1 + cond + dose), df, Bernoulli(), LogitLink()) |>
                  report!(st, "logit"; term = 2, show_or = true)
        @test startswith(report(st, "logit"; target = :latex), "\$\\text{OR} = ")

        glmm_fit = fit(MixedModel, @formula(resp ~ 1 + cond + dose + (1 | id)), df, Bernoulli(); progress = false) |>
                   report!(st, "glmm")
        k = only(filter(k -> startswith(k, "glmm.cond"), collect(keys(st))))
        @test haskey(st, k * ".or") && haskey(st, k * ".or_eq")
        # If upstream MixedModels.confint exhibits the GLMM dispersion bug, .ci/.or_ci must be omitted
        ci_g = confint(glmm_fit)
        ci_l = confint(glmm_fit.LMM)
        if !isapprox(Float64.(stderror(glmm_fit)), Float64.(stderror(glmm_fit.LMM)); rtol = 1e-6) &&
           isapprox(Float64.(collect(ci_g.upper .- ci_g.lower)), Float64.(collect(ci_l.upper .- ci_l.lower)); rtol = 1e-6)
            @test !haskey(st, k * ".ci") && !haskey(st, k * ".or_ci")
        end
        lmm_fit = fit(MixedModel, @formula(dv ~ 1 + cond + dose + (1 | id)), df; progress = false) |>
                  report!(st, "lmm.cond"; term = :cond, unit = "uV")
        @test haskey(st, "lmm.cond.ci") && occursin("\\mu\\text{V}", report(st, "lmm.cond"; target = :latex))

        x1, x2 = df.dv[df.cond .== "Treatment"], df.dv[df.cond .== "Control"]
        OneSampleTTest(x1 .- x2) |> report!(st, "ht.t1")
        UnequalVarianceTTest(x1, x2) |> report!(st, "ht.t2")
        CorrelationTest(x1, x2) |> report!(st, "ht.cor")
        MannWhitneyUTest(x1, x2) |> report!(st, "ht.mwu")
        SignedRankTest(x1 .- x2) |> report!(st, "ht.sr")
        KruskalWallisTest(x1, x2, x1 .+ 1) |> report!(st, "ht.kw")
        ChisqTest([28, 12, 15, 25]) |> report!(st, "ht.chisq")
        BinomialTest(34, 47) |> report!(st, "ht.binom")
        @test startswith(report(st, "ht.t1"; target = :latex), "\$t(39) = ")
        @test haskey(st, "ht.t2.ci")
        @test startswith(report(st, "ht.cor"; target = :text), "r(38) = ")
        @test startswith(report(st, "ht.mwu"; target = :text), "U = ")
        @test startswith(report(st, "ht.sr"; target = :text), "W = ")
        @test startswith(report(st, "ht.kw"; target = :text), "H(2) = ")
        @test startswith(report(st, "ht.chisq"; target = :latex), "\$\\chi^{2}(3, N = 80)")
        @test report(st, "ht.binom"; target = :text) == "34/47 (72.3%)"
        @test haskey(st, "ht.binom.p_str")
    end

    @testset "Target-agnostic table text, escaping & JSON round-trip" begin
        mktempdir() do dir
            jpath = joinpath(dir, "stats.json")
            st = ReportFun.ReportStore(jpath; source = "tbl_text", style = APA7(micro_symbol = :upgreek))
            report!(st, "sample.n", 47)

            tbl = ReportTable(
                ["Effect_name", :F => (1, 46), :chisq => 2, (:M, " (", :SD, ") [μV]"),
                 ReportFun.RawTarget(latex = "\\textbf{X}", typst = "#strong[X]", markdown = "**X**")],
                [
                    TableGroupRow(("Accuracy (%) & ", :etap2)),
                    ["Condition × Dose", 12.34, 5.67, "200–400 ms", "a < b [c] // #1 *s* _u_ | p"],
                    [("Cell ", :etap2), :t => 46, nothing, nothing, nothing],
                ];
                subheaders = ["", "", "", "Amplitude (μV)", ""],
                caption = ("Summary (", :N, " = ", ReportRef("sample.n"), ")"),
                note = ("Partial ", :etap2, "; ", :p, " < .05."),
                label = "tab:rich",
            )
            report!(st, "rich_tbl", tbl)

            # DataFrame piped directly into report! as a table
            df_t = DataFrame(group = [:Control, :Treatment], mean_rt = [412.3, 389.7], p_val = [0.0004, 0.24])
            @test (df_t |> report!(st, "df_tbl"; p_cols = [:p_val])) === df_t
            ReportFun.save!(st)

            # Lossless JSON round-trip
            s2 = ReportFun.load_store(jpath)
            t2 = s2.tables["rich_tbl"]
            @test t2.headers == tbl.headers
            @test t2.subheaders == tbl.subheaders
            @test t2.caption == tbl.caption
            @test t2.note == tbl.note
            @test t2.rows[1] == tbl.rows[1]
            @test t2.rows[3][1] == tbl.rows[3][1]
            @test t2.rows[3][2] == tbl.rows[3][2]

            tex = render_table(s2, "rich_tbl"; target = :latex)
            @test occursin("Effect\\_name", tex)
            @test occursin("\\multicolumn{1}{c}{\$F(1, 46)\$}", tex)
            @test occursin("\\multicolumn{1}{c}{\$\\chi^{2}(2)\$}", tex)
            @test occursin("\$M\$ (\$\\mathit{SD}\$) [\$\\upmu\$V]", tex)
            @test occursin("\\textbf{X}", tex)
            @test occursin("Accuracy (\\%) \\& \$\\eta_{p}^{2}\$", tex)
            @test occursin("Condition \$\\times\$ Dose", tex)
            @test occursin("Cell \$\\eta_{p}^{2}\$ & \$t(46)\$", tex)
            @test occursin("200--400 ms", tex)
            @test occursin("a \$<\$ b [c] // \\#1 *s* \\_u\\_ | p", tex)
            @test occursin("\\caption{Summary (\$N\$ = 47)}", tex)
            @test occursin("Partial \$\\eta_{p}^{2}\$; \$p\$ \$<\$ .05.", tex)

            md = render_table(s2, "rich_tbl"; target = :markdown)
            @test occursin("| Effect\\_name | *F*(1, 46) | \$\\chi^{2}\$(2) | *M* (*SD*) [μV] (Amplitude (μV)) | **X** |", md)
            @test occursin("Condition × Dose", md)
            @test occursin("\\| p", md)
            @test occursin(": Summary (*N* = 47) {#tab-rich}", md)

            typ = render_table(s2, "rich_tbl"; target = :typst)
            @test occursin("[\$F(1, 46)\$]", typ)
            @test occursin("[\$chi^2(2)\$]", typ)
            @test occursin("[\$M\$ (\$italic(\"SD\")\$) \\[μV\\]]", typ)
            @test occursin("[#strong[X]]", typ)
            @test occursin("[Condition × Dose]", typ)
            @test occursin("caption: [Summary (\$N\$ = 47)],", typ)

            df_tex = render_table(s2, "df_tbl"; target = :latex)
            @test occursin("mean\\_rt", df_tex) && occursin("Control", df_tex) && !occursin("\\text{Control}", df_tex)

            if HAS_QUARTO
                ReportFun.export_typst(s2, joinpath(dir, "rep.typ"))
                write(joinpath(dir, "rich.typ"), "#import \"rep.typ\": rep-table\n#rep-table(\"rich_tbl\")\n#rep-table(\"df_tbl\")\n")
                run(pipeline(Cmd(`quarto typst compile rich.typ rich.pdf`; dir = dir); stdout = devnull))
                @test isfile(joinpath(dir, "rich.pdf"))
                if HAS_PDFTOTEXT
                    txt = pdf_text(joinpath(dir, "rich.pdf"))
                    @test occursin("Condition × Dose", txt) && occursin("Summary", txt) && occursin("47", txt)
                    @test occursin("Control", txt) && !occursin("??", txt)
                end
            end
        end
    end

    @testset "Tables & end-to-end LaTeX / Typst / Quarto (content verified)" begin
        ReportFun.reset_session!()
        mktempdir() do dir
            jpath = joinpath(dir, "stats.json")
            report_to(
                jpath;
                source = "manuscript",
                latex = joinpath(dir, "stats.tex"),
                tables_dir = joinpath(dir, "tables"),
                typst = joinpath(dir, "rep.typ"),
                quarto = dir,
            )
            report!("exp1.cond"; F = 54.72, df = (1, 46), p = 2.1e-9, etap2 = 0.543)
            report!("exp1.int"; F = 0.01, df = (1, 46), p = 0.928, etap2 = 0.0002)
            report!("exp1.int_bf"; bf01 = 6.29)
            report!("anova_summary", ReportTable(
                ["Effect", :F => (1, 46), :p, :etap2, :bf01],
                [
                    TableGroupRow("Experiment 1"),
                    ["Condition", ReportRef("exp1.cond.F"), ReportRef("exp1.cond.p"), ReportRef("exp1.cond.es"), nothing],
                    ["Condition × Dose", ReportRef("exp1.int.F"), ReportRef("exp1.int.p"), ReportRef("exp1.int.es"), ReportRef("exp1.int_bf.bf01")],
                ];
                indent_rows = [false, true, true],
                caption = "ANOVA summary",
                note = ("Effect sizes are partial ", :etap2, "; ", :bf01, " quantifies null evidence."),
                label = "tbl-anova",
            ))

            @test occursin("|   Condition | 54.72 | < .001 | .543 | — |", render_table("anova_summary"; target = :markdown))
            @test occursin("table.cell(colspan: 5)", render_table("anova_summary"; target = :typst))
            @test isfile(joinpath(dir, "stats.tex"))
            @test isfile(joinpath(dir, "tables", "anova_summary.tex"))
            @test isfile(joinpath(dir, "rep.typ"))
            @test isfile(joinpath(dir, "_extensions", "rep", "rep.lua"))

            # Store-free manual exporter & flatten overloads also work
            @test isfile(ReportFun.export_latex(joinpath(dir, "stats_manual.tex")))
            @test isfile(ReportFun.export_typst(joinpath(dir, "rep_manual.typ")))
            @test isfile(ReportFun.export_quarto(joinpath(dir, "q_manual")).lua_path)

            # LaTeX: stats.tex, missing key (with underscore) still compiles, flatten matches
            mkpath(joinpath(dir, "sections"))
            write(joinpath(dir, "sections", "results.tex"), """
            \\section{Results}
            Main effect: \\rep{exp1.cond}. Interaction: \\rep{exp1.int}, \\rep{exp1.int_bf}.
            % commented \\rep{should_be_ignored}
            \\rep{table:anova_summary}
            """)
            preamble = "\\documentclass{article}\n\\usepackage{amsmath,booktabs,threeparttable}\n\\input{stats}\n\\begin{document}\n"
            write(joinpath(dir, "main.tex"), preamble * "\\input{sections/results}\n\\end{document}\n")
            write(joinpath(dir, "missing.tex"), preamble * "Missing: \\rep{not_recorded.int_bf}.\n\\end{document}\n")

            flat = flatten_latex(joinpath(dir, "main.tex"); output_tex = joinpath(dir, "main_flat.tex"), inline_inputs = true)
            @test !occursin("\\rep{", replace(flat, r"%.*" => ""))
            @test occursin("\$F(1, 46) = 54.72\$, \$p < .001\$, \$\\eta_{p}^{2} = .543\$", flat)
            @test_throws KeyError flatten_latex(joinpath(dir, "missing.tex"), jpath)

            if HAS_PDFLATEX
                for f in ("main", "main_flat", "missing")
                    run(pipeline(Cmd(`pdflatex -interaction=nonstopmode -halt-on-error $f.tex`; dir = dir); stdout = devnull))
                    @test isfile(joinpath(dir, "$f.pdf"))
                end
                if HAS_PDFTOTEXT
                    for f in ("main", "main_flat")
                        txt = pdf_text(joinpath(dir, "$f.pdf"))
                        @test occursin("54.72", txt) && occursin("6.29", txt) && occursin("ANOVA summary", txt) && !occursin("??", txt)
                    end
                    @test occursin("??not_recorded.int_bf??", pdf_text(joinpath(dir, "missing.pdf")))
                end
            end

            # Typst (including #rep-table!)
            write(joinpath(dir, "paper.typ"), """
            #import "rep.typ": rep, rep-table, rep-raw
            = Results
            Main effect: #rep("exp1.cond"). Interaction: #rep("exp1.int"), #rep("exp1.int_bf").
            Raw F: #str(rep-raw("exp1.cond").at("F")).
            #rep-table("anova_summary")
            """)
            if HAS_QUARTO
                run(pipeline(Cmd(`quarto typst compile paper.typ paper.pdf`; dir = dir); stdout = devnull))
                if HAS_PDFTOTEXT
                    txt = pdf_text(joinpath(dir, "paper.pdf"))
                    @test occursin("54.72", txt) && occursin("6.29", txt) && occursin("Raw F: 54.72", txt)
                    @test occursin("Experiment 1", txt) && occursin("Condition × Dose", txt) && occursin("ANOVA summary", txt)
                    @test !occursin("??", txt)
                end
            end

            # Quarto (HTML + Word, including @tbl-anova cross-reference)
            write(joinpath(dir, "manuscript.qmd"), """
            ---
            title: "ReportFun Quarto Test"
            ---

            See @tbl-anova. Condition: {{< rep exp1.cond >}} (F cell {{< rep exp1.cond F >}}).

            {{< rep table:anova_summary >}}
            """)
            if HAS_QUARTO
                run(pipeline(Cmd(`quarto render manuscript.qmd --to html --quiet`; dir = dir); stdout = devnull))
                html = read(joinpath(dir, "manuscript.html"), String)
                @test occursin("<i>F</i>(1, 46) = 54.72", html)
                @test occursin("<sub>p</sub><sup>2</sup> = .543", html)
                @test occursin("Condition × Dose", html)
                @test !occursin("?@tbl-anova", html) && !occursin("{#tbl-anova}", html)
                @test !occursin("??", html)
                run(pipeline(Cmd(`quarto render manuscript.qmd --to docx --quiet`; dir = dir); stdout = devnull))
                if HAS_UNZIP
                    xml = read(`unzip -p $(joinpath(dir, "manuscript.docx")) word/document.xml`, String)
                    @test occursin("54.72", xml) && occursin("Condition × Dose", xml)
                    @test !occursin("?@tbl-anova", xml) && !occursin("{#tbl-anova}", xml)
                    @test !occursin("??", xml)
                end
            end
        end
        ReportFun.reset_session!()
    end

    @testset "Significance stars (1.2)" begin
        apa = APA7()
        @test format_p(0.0002, apa; target = :latex, stars = true) == "\$p < .001\$\$^{***}\$"
        @test format_p(0.005, apa; target = :latex, bare = true, stars = true) == ".005\$^{**}\$"
        @test format_p(0.03, apa; target = :typst, bare = true, stars = true) == ".030#super[\\*]"
        @test format_p(0.03, apa; target = :markdown, bare = true, stars = true) == ".030^\\*^"
        @test format_p(0.03, apa; target = :html, bare = true, stars = true) == ".030<sup>*</sup>"
        @test format_p(0.25, apa; target = :text, bare = true, stars = true) == ".250"
        @test format_p(0.0002, apa; target = :text, stars = :only) == "***"
        @test format_p(0.005, apa; target = :markdown, stars = :only) == "\\*\\*"
        @test format_p(0.03, apa; target = :typst, stars = :only) == "\\*"
        @test format_p(0.25, apa; target = :latex, stars = :only) == ""

        # Custom thresholds (including dagger) + sig_ns survive JSON round-trip
        st_custom = APA7(
            sig_thresholds = Pair{Float64,String}[0.001 => "***", 0.01 => "**", 0.05 => "*", 0.10 => "†"],
            sig_ns = "ns",
        )
        @test format_p(0.07, st_custom; target = :latex, bare = true, stars = true) == ".070\$^{\\dagger}\$"
        @test format_p(0.07, st_custom; target = :latex, stars = :only) == "\\textdagger{}"
        @test format_p(0.40, st_custom; target = :text, stars = :only) == "ns"
        mktempdir() do dir
            jp = joinpath(dir, "stars_style.json")
            s = ReportFun.ReportStore(jp; source = "s", style = st_custom)
            report!(s, "a"; F = 10.0, df = (1, 20), p = 0.0004)
            report!(s, "b"; F = 1.0, df = (1, 20), p = 0.40)
            ReportFun.save!(s)
            s2 = ReportFun.load_store(jp)
            @test ReportFun.style_config(s2.style) == ReportFun.style_config(st_custom)
            @test report(s2, "a.stars"; target = :text) == "***"
            @test report(s2, "b.stars"; target = :text) == "ns"
        end

        # DataFrame tables: star_cols, p_stars = :attach and :column, note = :auto
        df_p = DataFrame(Effect = ["A", "B", "C"], F = [12.3, 5.1, 0.4], p = [0.0004, 0.032, 0.54])
        t_col = ReportTable("t_col", df_p; p_cols = [:p], p_stars = :column, note = :auto)
        tex_col = render_table(t_col; target = :latex)
        @test occursin("A & 12.30 & \$< .001\$ & ***", tex_col)
        @test occursin("B & 5.10 & .032 & *", tex_col)
        @test occursin("C & 0.40 & .540 & ", tex_col)
        @test occursin("*\$p\$ \$<\$ .05, **\$p\$ \$<\$ .01, ***\$p\$ \$<\$ .001.", tex_col)

        t_att = ReportTable("t_att", df_p; p_cols = [:p], p_stars = :attach, note = :auto)
        @test occursin("\$< .001\$\$^{***}\$", render_table(t_att; target = :latex))
        @test occursin(".032^\\*^", render_table(t_att; target = :markdown))
        @test occursin(".032#super[\\*]", render_table(t_att; target = :typst))

        t_star_only = ReportTable("t_star", df_p; star_cols = [:p], headers = ["Effect", :F, "Sig."])
        @test occursin("A & 12.30 & ***", render_table(t_star_only; target = :latex))
    end

    @testset "Sphericity, Mauchly, Jackknife Fc, ANOVA sub-keys & t-test means (1.4 & 1.5)" begin
        st = ReportFun.ReportStore()

        # ANOVA: mse/ssn/ssd/n, eps_gg / eps_hf, show_eps, jackknife Fc, Mauchly
        report!(st, "aov.gg"; F = 4.21, df = (1.52, 28.88), p = 0.031, etap2 = 0.181,
                eps_gg = 0.76, mse = 1124.5, ssn = 9468.2, ssd = 32475.6, n = 20,
                mauchly_w = 0.642, mauchly_p = 0.012)
        @test report(st, "aov.gg"; target = :latex) ==
              "\$F(1.52, 28.88) = 4.21\$, \$p = .031\$, \$\\eta_{p}^{2} = .181\$, \$\\varepsilon_{\\text{GG}} = .76\$"
        @test report(st, "aov.gg.eps_gg"; target = :text) == ".76"
        @test report(st, "aov.gg.mse"; target = :text) == "1,124.50"
        @test report(st, "aov.gg.mse_str"; target = :latex) == "\$\\mathit{MSE} = 1{,}124.50\$"
        @test report(st, "aov.gg.ssn"; target = :text) == "9,468.20"
        @test report(st, "aov.gg.ssd"; target = :text) == "32,475.60"
        @test report(st, "aov.gg.n"; target = :text) == "20"
        @test report(st, "aov.gg.mauchly_w"; target = :text) == ".64"
        @test report(st, "aov.gg.mauchly_str"; target = :latex) == "\$W = .64\$, \$p = .012\$"
        @test report(st, "aov.gg.stars"; target = :text) == "*"

        # HF epsilon = 1.00 with show_eps = :always vs :never
        report!(st, "aov.hf_show"; F = 3.1, df = (2, 38), p = 0.056, eps_hf = 1.0, show_eps = :always)
        report!(st, "aov.hf_hide"; F = 3.1, df = (1.6, 30.4), p = 0.068, eps_hf = 0.80, show_eps = :never)
        @test occursin("\\varepsilon_{\\text{HF}} = 1.00", report(st, "aov.hf_show"; target = :latex))
        @test !occursin("\\varepsilon", report(st, "aov.hf_hide"; target = :latex))
        @test report(st, "aov.hf_hide.eps_hf"; target = :text) == ".80"

        # Jackknife Fc
        report!(st, "lrp.fc"; Fc = 8.45, df = (1, 19), p = 0.009)
        report!(st, "lrp.jk"; F = 8.45, df = (1, 19), p = 0.009, jackknife = true)
        @test report(st, "lrp.fc"; target = :latex) == "\$F_{c}(1, 19) = 8.45\$, \$p = .009\$"
        @test report(st, "lrp.fc"; target = :markdown) == "*F*~c~(1, 19) = 8.45, *p* = .009"
        @test report(st, "lrp.fc.Fc"; target = :text) == "8.45"
        @test report(st, "lrp.jk"; target = :latex) == report(st, "lrp.fc"; target = :latex)

        # Standalone Mauchly's test (bounded W drops leading zero in APA, keeps in Lancet)
        report!(st, "sph.time"; mauchly_w = 0.642, p = 0.012)
        @test report(st, "sph.time"; target = :latex) == "\$W = .64\$, \$p = .012\$"
        @test report(st, "sph.time"; style = Lancet(), target = :text) == "W = 0.64, P = 0.012"
        @test report(st, "sph.time.stars"; target = :text) == "*"

        # AnovaFun 3-level within-subject ANOVA + sphericity_check attachment
        rng = MersenneTwister(123)
        rows3 = NamedTuple[]
        for s in 1:18, a in ("A1", "A2", "A3"), b in ("B1", "B2")
            val = 500 + (a == "A2" ? 15 : (a == "A3" ? 45 : 0)) + (b == "B2" ? 25 : 0) +
                  (a == "A3" ? 2.5 * s : 0.3 * s) + randn(rng) * 20
            push!(rows3, (id = s, A = a, B = b, RT = val))
        end
        df3 = DataFrame(rows3)
        aov3 = anova(df3, :RT, :id; within = [:A, :B], correction = :GG)
        sph3 = sphericity_check(aov3)
        aov3 |> report!(st, "aov3"; epsilon_type = :GG, sphericity = sph3)
        @test haskey(st, "aov3.a.mse") && haskey(st, "aov3.a.ssn") && haskey(st, "aov3.a.ssd") && haskey(st, "aov3.a.n")
        @test report(st, "aov3.a.n") == "18"
        @test haskey(st, "aov3.a.mauchly_w") && haskey(st, "aov3.a.mauchly_str")
        @test occursin("\\varepsilon_{\\text{GG}}", report(st, "aov3.a"; target = :latex))

        # Two-group means on t-tests (direct, AnovaFun.paired_ttest, HypothesisTests)
        report!(st, "tt.grp"; t = -4.21, df = 29, p = 0.0002, dz = -0.77,
                means = (500.2, 548.7), sds = (42.1, 48.3), unit = "ms", digits = 0)
        @test report(st, "tt.grp.means_str"; target = :text) == "500 vs. 549 ms"
        @test report(st, "tt.grp.means_str"; target = :latex) == "500 vs. \$549\\,\\text{ms}\$"
        @test report(st, "tt.grp.m1_sd1_str"; target = :text) == "M = 500 ms, SD = 42 ms"
        @test report(st, "tt.grp.m2_sd2_str"; target = :text) == "M = 549 ms, SD = 48 ms"
        @test report(st, "tt.grp.stars"; target = :text) == "***"

        x1 = df3.RT[df3.B .== "B1"]
        x2 = df3.RT[df3.B .== "B2"]
        paired_ttest(x1, x2) |> report!(st, "tt.af"; means = (sum(x1) / length(x1), sum(x2) / length(x2)), unit = "ms", digits = 1)
        @test occursin(" vs. ", report(st, "tt.af.means_str"; target = :text))
        @test endswith(report(st, "tt.af.means_str"; target = :text), " ms")

        EqualVarianceTTest(x1, x2) |> report!(st, "tt.ht"; means = (510.0, 535.0), means_sep = " vs ", digits = 0)
        @test report(st, "tt.ht.means_str"; target = :latex) == "510 vs 535"
    end

    @testset "LaTeX table layout options & siunitx :S alignment (1.3)" begin
        tbl = ReportTable(
            "layout_tbl",
            ["Effect", :F, :p, :etap2],
            [
                ["Condition", 54.72, ReportFun._num_cell(0.0002; is_p = true), ReportFun._num_cell(0.543; digits = 3, bounded = true)],
                ["Negative", -6.11, ReportFun._num_cell(0.032; is_p = true, attach_stars = true), nothing],
            ];
            align = [:l, :S, :S, :S],
            caption = "Layout test",
            label = "tbl:layout",
            note = "Test note.",
        )

        # Default floating + siunitx S column formatting
        tex_si = render_table(tbl; target = :latex)
        @test occursin("\\begin{tabular}{@{}lSSS@{}}", tex_si)
        @test occursin("Condition & 54.72 & < .001 & .543", tex_si)
        @test occursin("Negative & -6.11 & {.032\$^{*}\$} & \\multicolumn{1}{c}{---}", tex_si)
        @test occursin("---:", render_table(tbl; target = :markdown))
        @test occursin("right)", render_table(tbl; target = :typst))

        # floating = false vs only_contents = true
        tex_nf = render_table(tbl; floating = false)
        @test startswith(tex_nf, "\\begin{tabular}") && !occursin("\\begin{table}", tex_nf)
        tex_oc = render_table(tbl; only_contents = true)
        @test startswith(tex_oc, "\\toprule") && endswith(tex_oc, "\\bottomrule") && !occursin("\\begin{tabular}", tex_oc)

        # two_column, landscape, placement, font_size = nothing
        tex_2c = render_table(tbl; two_column = true, placement = "t", font_size = "small")
        @test occursin("\\begin{table*}[t]", tex_2c) && occursin("\\end{table*}", tex_2c) && occursin("\\small", tex_2c)
        tex_ls = render_table(tbl; landscape = true, two_column = true, placement = "", font_size = nothing)
        @test occursin("\\begin{sidewaystable*}", tex_ls) && !occursin("\\footnotesize\n    \\begin{tabular}", tex_ls)

        # longtable (+ landscape)
        tex_lt = render_table(tbl; environment = :longtable, landscape = true)
        @test occursin("\\begin{landscape}", tex_lt) && occursin("\\begin{longtable}{@{}lSSS@{}}", tex_lt)
        @test occursin("\\endfirsthead", tex_lt) && occursin("\\endhead", tex_lt) && occursin("\\endlastfoot", tex_lt)
        @test !occursin("\\begin{table}", tex_lt)

        # LatexTableOptions JSON round-trip (non-default stored; default omitted)
        mktempdir() do dir
            jp = joinpath(dir, "lopts.json")
            st = ReportFun.ReportStore(jp; source = "lopts")
            t_lt = ReportTable("lt", ["A", "B"], [["x", 1.23]]; environment = :longtable, font_size = "small")
            t_def = ReportTable("def", ["A", "B"], [["x", 1.23]])
            report!(st, t_lt)
            report!(st, t_def)
            ReportFun.save!(st)

            raw_json = JSON.parse(read(jp, String))
            @test haskey(raw_json["tables"]["lt"], "latex_options")
            @test !haskey(raw_json["tables"]["def"], "latex_options")

            s2 = ReportFun.load_store(jp)
            @test s2.tables["lt"].latex_options.environment === :longtable
            @test s2.tables["lt"].latex_options.font_size == "small"
            @test s2.tables["def"].latex_options == ReportFun.LatexTableOptions()

            # End-to-end pdflatex compilation of siunitx, longtable, sidewaystable, table*, floating=false, only_contents=true
            if HAS_PDFLATEX
                tex_doc = """
                \\documentclass{article}
                \\usepackage{amsmath,booktabs,threeparttable,longtable,siunitx,rotating,pdflscape}
                \\begin{document}
                $(render_table(tbl; target = :latex))

                $(render_table(tbl; target = :latex, two_column = true))

                $(render_table(tbl; target = :latex, landscape = true))

                $(render_table(tbl; target = :latex, environment = :longtable))

                \\begin{center}
                $(render_table(tbl; target = :latex, floating = false))
                \\end{center}

                \\begin{tabular}{@{}lSSS@{}}
                $(render_table(tbl; target = :latex, only_contents = true))
                \\end{tabular}
                \\end{document}
                """
                write(joinpath(dir, "layouts.tex"), tex_doc)
                run(pipeline(Cmd(`pdflatex -interaction=nonstopmode -halt-on-error layouts.tex`; dir = dir); stdout = devnull))
                @test isfile(joinpath(dir, "layouts.pdf"))
            end
        end
    end

    @testset "One-liner model & ANOVA ReportTable builders (1.1)" begin
        rng = MersenneTwister(99)
        rows = NamedTuple[]
        for s in 1:18
            sb = 15.0 * randn(rng)
            for (ia, a) in enumerate(("A1", "A2", "A3")), (ib, b) in enumerate(("B1", "B2"))
                rt = 500 + 20 * (ia - 1) + 30 * (ib - 1) + sb + (ia == 3 ? 3.0 * s : 0.0) + 18 * randn(rng)
                er = 5 + 3 * (ia - 1) + 4 * (ib - 1) + 0.1 * sb + 2 * randn(rng)
                resp = rand(rng) < 1.0 / (1.0 + exp(-(0.8 - 0.9 * (ib == 2) + 0.5 * (ia == 3) + 0.02 * sb)))
                push!(rows, (id = s, A = a, B = b, RT = rt, ER = er, resp = resp))
            end
        end
        df = DataFrame(rows)
        df2x2 = filter(r -> r.A != "A3", df)

        aov_2x2 = anova(df2x2, :RT, :id; within = [:A, :B])
        aov_rt = anova(df, :RT, :id; within = [:A, :B], correction = :GG)
        aov_er = anova(df, :ER, :id; within = [:A, :B], correction = :GG)

        # Uniform 2×2 ANOVA puts F(1, 17) in header; restyling APA7 → Nature changes eta2 digits & leading zeros
        t_2x2 = ReportTable("aov2x2", aov_2x2; effect_map = Dict("A" => "Factor A", "B" => "Factor B", "A × B" => "A × B"))
        tex_apa = render_table(t_2x2; style = APA7(), target = :latex)
        tex_nat = render_table(t_2x2; style = Nature(), target = :latex)
        @test occursin("\$F(1, 17)\$", tex_apa) && occursin("Factor A", tex_apa) && occursin("Effect sizes are partial", tex_apa)
        @test occursin("0.", tex_nat) # Nature uses leading zeros on bounded quantities

        # 3-level GG-corrected ANOVA uses df column + auto epsilon column + stars
        t_gg = ReportTable("aov_gg", aov_rt; epsilon_type = :GG, include_stars = :column, include_mse = true)
        tex_gg = render_table(t_gg; target = :latex)
        @test occursin("\$\\mathit{df}\$", tex_gg) && occursin("\$\\mathit{MSE}\$", tex_gg)
        @test occursin("\$\\varepsilon_{\\text{GG}}\$", tex_gg)
        @test occursin("Greenhouse--Geisser sphericity corrections", tex_gg)

        # Linked report!(...; table = ...) with separate slug map vs display map & attached stars
        st = ReportFun.ReportStore()
        aov_2x2 |> report!(
            st, "rt";
            effect_map = Dict("A" => "a_eff", "B" => "b_eff", "A × B" => "ab_eff"),
            table = "rt_anova",
            table_kwargs = (; effect_map = Dict("A" => "Factor A"), include_stars = :attach, caption = "RT ANOVA"),
        )
        @test haskey(st, "rt.a_eff.F") && haskey(st.tables, "rt_anova")
        tex_linked = render_table(st, "rt_anova"; target = :latex)
        @test occursin("Factor A", tex_linked) && occursin("RT ANOVA", tex_linked)

        # Stacked multi-ANOVA
        t_multi_aov = ReportTable("both_aov", ["Reaction Time" => aov_rt, "Error Rate" => aov_er]; df_mode = :split)
        tex_ma = render_table(t_multi_aov; target = :latex)
        @test occursin("\\textit{Reaction Time}", tex_ma) && occursin("\\textit{Error Rate}", tex_ma)
        @test occursin("\\mathit{df}_{1}", tex_ma) && occursin("\\mathit{df}_{2}", tex_ma)

        # EmmeansResult: single DV (factor splitting, grouped multi-effect) + multi-DV side-by-side
        em_rt = emmeans(aov_rt)
        em_er = emmeans(aov_er)
        t_em1 = ReportTable("em1", em_rt; effect = "A × B", digits = 1, format = :columns, columns = [:M, :SD, :CI])
        tex_em1 = render_table(t_em1; target = :latex)
        @test occursin("A & \\multicolumn{1}{c}{B}", tex_em1) && occursin("95\\% CI", tex_em1)
        @test !occursin("Grand Mean", tex_em1)

        t_em_all = ReportTable("em_all", em_rt; format = :m_ci, digits = 1)
        @test occursin("\\textit{A}", render_table(t_em_all; target = :latex))

        t_em_multi = ReportTable("means_both", ["RT (ms)" => em_rt, "Error (%)" => em_er]; effect = "A × B", digits = [0, 1], format = :m_sd)
        tex_em_m = render_table(t_em_multi; target = :latex)
        @test occursin("RT (ms)", tex_em_m) && occursin("Error (\\%)", tex_em_m)
        @test occursin("\$M\$ (\$\\mathit{SD}\$)", tex_em_m)
        t_em_vec = ReportTable([em_rt, em_er]; effect = "B", digits = 1)
        @test occursin("RT", render_table(t_em_vec; target = :markdown)) && occursin("ER", render_table(t_em_vec; target = :markdown))

        # PairwiseResult table (auto-grouped by Context)
        pw = pairwise(em_rt; simple = :B)
        t_pw = ReportTable("pw_tbl", pw; digits = 1, unit = "ms", include_stars = :attach)
        tex_pw = render_table(t_pw; target = :latex)
        @test occursin("Estimate (ms)", tex_pw) && occursin("\\textit{A = A1}", tex_pw) && occursin("\\textit{A = A3}", tex_pw)

        # GLM & MixedModels single + multi-model tables & report!(...; table = ...)
        lm1 = lm(@formula(RT ~ 1 + B), df)
        lm2 = lm(@formula(RT ~ 1 + A + B), df)
        glm_fit = glm(@formula(resp ~ 1 + A + B), df, Bernoulli(), LogitLink())
        lmm_fit = fit(MixedModel, @formula(RT ~ 1 + A + B + (1 | id)), df; progress = false)

        t_lm = ReportTable("lm_tbl", lm2; include_stars = :column, coef_map = Dict("(Intercept)" => "Intercept"))
        tex_lm = render_table(t_lm; target = :latex)
        @test occursin("Intercept", tex_lm) && occursin("\$R^{2}\$", tex_lm) && occursin("\$t(", tex_lm)

        t_glm = ReportTable("glm_tbl", glm_fit)
        tex_glm = render_table(t_glm; target = :latex)
        @test occursin("\$\\text{OR}\$", tex_glm) && occursin("OR 95\\% CI", tex_glm)

        t_lmm = ReportTable("lmm_tbl", lmm_fit; include_stars = :attach)
        @test occursin("\$z\$", render_table(t_lmm; target = :latex))

        # Multi-model comparison mixing OLS (GLM) + LMM (MixedModels)
        t_cmp = ReportTable("models_cmp", ["OLS (B)" => lm1, "OLS (A+B)" => lm2, "LMM" => lmm_fit]; include_stars = :attach)
        tex_cmp = render_table(t_cmp; target = :latex)
        @test occursin("OLS (B)", tex_cmp) && occursin("LMM", tex_cmp)
        @test occursin("\\textit{Model fit}", tex_cmp) && occursin("\\multicolumn{1}{c}{---}", tex_cmp)
        @test occursin("AIC", tex_cmp)

        # report!(...; table = true) on GLM, MixedModels, EmmeansResult, PairwiseResult
        lm2 |> report!(st, "ols"; table = true)
        lmm_fit |> report!(st, "lmm"; table = "lmm_t")
        em_rt |> report!(st, "em"; table = true)
        pw |> report!(st, "pw"; table = true)
        @test all(k -> haskey(st.tables, k), ("ols", "lmm_t", "em", "pw"))

        # Lossless JSON round-trip + end-to-end pdflatex & Typst compilation of generated tables
        mktempdir() do dir
            jp = joinpath(dir, "models.json")
            st2 = ReportFun.ReportStore(jp; source = "models")
            for tbl_obj in (t_2x2, t_gg, t_multi_aov, t_em_multi, t_pw, t_lm, t_glm, t_cmp)
                report!(st2, tbl_obj)
            end
            ReportFun.save!(st2)
            s_loaded = ReportFun.load_store(jp)
            for tname in ("aov2x2", "aov_gg", "both_aov", "means_both", "pw_tbl", "lm_tbl", "glm_tbl", "models_cmp")
                @test render_table(s_loaded, tname; target = :latex) == render_table(st2, tname; target = :latex)
                @test render_table(s_loaded, tname; target = :typst) == render_table(st2, tname; target = :typst)
                @test render_table(s_loaded, tname; target = :markdown) == render_table(st2, tname; target = :markdown)
            end

            if HAS_PDFLATEX
                ReportFun.export_latex(s_loaded, joinpath(dir, "stats.tex"))
                write(joinpath(dir, "all_tables.tex"), """
                \\documentclass{article}
                \\usepackage{amsmath,booktabs,threeparttable}
                \\input{stats}
                \\begin{document}
                \\rep{table:aov2x2}
                \\rep{table:aov_gg}
                \\rep{table:both_aov}
                \\rep{table:means_both}
                \\rep{table:pw_tbl}
                \\rep{table:lm_tbl}
                \\rep{table:glm_tbl}
                \\rep{table:models_cmp}
                \\end{document}
                """)
                run(pipeline(Cmd(`pdflatex -interaction=nonstopmode -halt-on-error all_tables.tex`; dir = dir); stdout = devnull))
                @test isfile(joinpath(dir, "all_tables.pdf"))
            end

            if HAS_QUARTO
                ReportFun.export_typst(s_loaded, joinpath(dir, "rep.typ"))
                write(joinpath(dir, "all_tables.typ"), """
                #import "rep.typ": rep-table
                #rep-table("aov2x2")
                #rep-table("aov_gg")
                #rep-table("means_both")
                #rep-table("models_cmp")
                """)
                run(pipeline(Cmd(`quarto typst compile all_tables.typ all_tables.pdf`; dir = dir); stdout = devnull))
                @test isfile(joinpath(dir, "all_tables.pdf"))
            end
        end
    end

    @testset "Spanners, richer DataFrame tables, HTML/text targets & MIME display (2.1–2.3)" begin
        # Explicit spanners across all 5 targets + JSON round-trip
        tbl_sp = ReportTable(
            "sp_tbl",
            ["Previous", "Current", :M, :SD, :M, :SD],
            [
                ["Congruent", "Congruent", 524.1, 17.5, 4.2, 2.1],
                ["Congruent", "Incongruent", 577.8, 22.6, 8.9, 3.4],
            ];
            spanners = ["Reaction Time (ms)" => 3:4, "Error Rate (%)" => 5:6],
            align = [:l, :l, :r, :r, :r, :r],
            caption = "Performance by Condition",
            note = "Values are condition means.",
            label = "tbl-perf",
        )
        tex_sp = render_table(tbl_sp; target = :latex)
        @test occursin("\\multicolumn{2}{c}{Reaction Time (ms)} & \\multicolumn{2}{c}{Error Rate (\\%)}", tex_sp)
        @test occursin("\\cmidrule(lr){3-4} \\cmidrule(lr){5-6}", tex_sp)

        typ_sp = render_table(tbl_sp; target = :typst)
        @test occursin("table.cell(colspan: 2, align: center)[Reaction Time (ms)]", typ_sp)
        @test occursin("table.hline(start: 2, end: 4, stroke: 0.4pt)", typ_sp)

        md_sp = render_table(tbl_sp; target = :markdown)
        @test occursin("Reaction Time (ms): *M*", md_sp) && occursin("Error Rate (%): *SD*", md_sp)

        html_sp = render_table(tbl_sp; target = :html)
        @test occursin("<table class=\"reportfun-table\" id=\"tbl-perf\"", html_sp)
        @test occursin("<th colspan=\"2\"", html_sp) && occursin("Reaction Time (ms)", html_sp)
        @test occursin("<em>Note.</em>", html_sp)

        txt_sp = render_table(tbl_sp; target = :text)
        @test occursin("Reaction Time (ms)", txt_sp) && occursin("Error Rate (%)", txt_sp)
        @test occursin("524.10", txt_sp) && occursin("Note. Values are condition means.", txt_sp)

        # Validation of bad spanners
        @test_throws ArgumentError ReportTable(["A", "B"], [["x", 1]]; spanners = ["Bad" => 2:3])
        @test_throws ArgumentError ReportTable(["A", "B", "C"], [["x", 1, 2]]; spanners = ["S1" => 1:2, "S2" => 2:3])

        # Richer DataFrame -> ReportTable: group_col, int_cols, pct_cols, combine_cols
        df_rich = DataFrame(
            Exp = ["Exp 1", "Exp 1", "Exp 2", "Exp 2"],
            Cond = ["Congruent", "Incongruent", "Congruent", "Incongruent"],
            N = [30.0, 30.0, 1200.0, 1200.0],
            M = [524.1, 577.8, 510.2, 555.4],
            SD = [17.5, 22.6, 15.2, 19.8],
            Acc = [95.8, 91.1, 96.2, 92.5],
            Lo = [517.6, 569.4, 505.0, 548.1],
            Hi = [530.6, 586.2, 515.4, 562.7],
        )
        t_df = ReportTable(
            "df_rich", df_rich;
            group_col = :Exp,
            int_cols = [:N],
            pct_cols = [:Acc],
            combine_cols = [(:M, :SD) => :m_sd, (:Lo, :Hi) => :ci],
            digits = 1,
        )
        tex_df = render_table(t_df; target = :latex)
        @test occursin("\\textit{Exp 1}", tex_df) && occursin("\\textit{Exp 2}", tex_df)
        @test occursin("\\quad Congruent & 30 & 524.1 (17.5) & 95.8\\% & \$[517.6, 530.6]\$", tex_df)
        @test occursin("1{,}200", tex_df)

        # combine_cols with :m_pm_sd
        t_pm = ReportTable("df_pm", df_rich; columns = [:Cond, :M, :SD], combine_cols = [(:M, :SD) => :m_pm_sd], digits = 1)
        @test occursin("\$524.1 \\pm 17.5\$", render_table(t_pm; target = :latex))
        @test occursin("524.1 ± 17.5", render_table(t_pm; target = :text))
        @test occursin("524.1 &plusmn; 17.5", render_table(t_pm; target = :html))

        # Batch descriptives from summary DataFrame (key_cols + table = true)
        st_b = ReportFun.ReportStore()
        df_cells = DataFrame(
            Prev = ["Congruent", "Congruent", "Incongruent", "Incongruent"],
            Curr = ["Congruent", "Incongruent", "Congruent", "Incongruent"],
            M = [524.1, 577.8, 541.6, 561.8],
            SD = [17.5, 22.6, 20.1, 22.8],
            N = [30, 30, 30, 30],
        )
        @test (df_cells |> report!(st_b, "cells"; key_cols = [:Prev, :Curr], unit = "ms", digits = 1, table = "cells_tbl")) === df_cells
        @test report(st_b, "cells.congruent_incongruent.m"; target = :text) == "577.8 ms"
        @test report(st_b, "cells.congruent_incongruent.m_pm_sd"; target = :text) == "577.8 ± 22.6 ms"
        @test report(st_b, "cells.incongruent_congruent.n"; target = :text) == "30"
        @test haskey(st_b.tables, "cells_tbl")

        # Multi-DV EmmeansResult format = :columns automatically uses spanners
        rng = MersenneTwister(7)
        df_em = DataFrame(
            id = repeat(1:10, inner = 2),
            Cond = repeat(["A", "B"], outer = 10),
            RT = 500 .+ 30 .* repeat([0, 1], outer = 10) .+ 10 .* randn(rng, 20),
            ER = 5 .+ 3 .* repeat([0, 1], outer = 10) .+ randn(rng, 20),
        )
        em1 = emmeans(anova(df_em, :RT, :id; within = [:Cond]))
        em2 = emmeans(anova(df_em, :ER, :id; within = [:Cond]))
        t_em_sp = ReportTable(["RT (ms)" => em1, "Error (%)" => em2]; effect = "Cond", format = :columns, columns = [:M, :SD], digits = [0, 1])
        @test length(t_em_sp.spanners) == 2
        @test occursin("\\multicolumn{2}{c}{RT (ms)}", render_table(t_em_sp; target = :latex))
        @test occursin("\\cmidrule(lr){2-3} \\cmidrule(lr){4-5}", render_table(t_em_sp; target = :latex))

        # Rich MIME show methods on ReportTable (including unresolved ReportRef) and ReportEntry
        t_ref = ReportTable("ref_show", ["K", "V"], [["A", ReportRef("missing.key")]])
        @test occursin("??missing.key??", sprint(show, MIME("text/plain"), t_ref))
        @test occursin("<table", sprint(show, MIME("text/html"), tbl_sp))
        @test occursin("| Previous |", sprint(show, MIME("text/markdown"), tbl_sp))
        @test occursin("\\begin{table}", sprint(show, MIME("text/latex"), tbl_sp))
        @test startswith(sprint(show, tbl_sp), "ReportTable(\"sp_tbl\"")

        e_show = ReportFun.ReportEntry(:anova, Dict("dfn" => 1.0, "dfd" => 29.0, "F" => 10.5, "p" => 0.003))
        @test sprint(show, MIME("text/plain"), e_show) == "F(1, 29) = 10.50, p = .003"
        @test sprint(show, MIME("text/html"), e_show) == "<i>F</i>(1, 29) = 10.50, <i>p</i> = .003"
        @test sprint(show, MIME("text/markdown"), e_show) == "*F*(1, 29) = 10.50, *p* = .003"
        @test sprint(show, MIME("text/latex"), e_show) == "\$F(1, 29) = 10.50\$, \$p = .003\$"
        @test occursin("ReportEntry(:nope", sprint(show, ReportFun.ReportEntry(:nope, Dict{String,Any}())))

        # JSON round-trip + real pdflatex & Typst compile of spanners table
        mktempdir() do dir
            jp = joinpath(dir, "sp.json")
            st_sp = ReportFun.ReportStore(jp; source = "sp")
            report!(st_sp, tbl_sp)
            ReportFun.save!(st_sp)
            s_re = ReportFun.load_store(jp)
            @test s_re.tables["sp_tbl"].spanners == tbl_sp.spanners
            @test render_table(s_re, "sp_tbl"; target = :latex) == tex_sp
            @test render_table(s_re, "sp_tbl"; target = :html) == html_sp
            rendered_j = JSON.parse(read(ReportFun.rendered_path(jp), String))
            @test haskey(rendered_j["tables"]["sp_tbl"], "html")

            if HAS_PDFLATEX
                write(joinpath(dir, "sp.tex"), """
                \\documentclass{article}
                \\usepackage{amsmath,booktabs,threeparttable}
                \\begin{document}
                $(tex_sp)
                $(tex_df)
                \\end{document}
                """)
                run(pipeline(Cmd(`pdflatex -interaction=nonstopmode -halt-on-error sp.tex`; dir = dir); stdout = devnull))
                @test isfile(joinpath(dir, "sp.pdf"))
            end
            if HAS_QUARTO
                ReportFun.export_typst(s_re, joinpath(dir, "rep.typ"))
                write(joinpath(dir, "sp.typ"), "#import \"rep.typ\": rep-table\n#rep-table(\"sp_tbl\")\n")
                run(pipeline(Cmd(`quarto typst compile sp.typ sp.pdf`; dir = dir); stdout = devnull))
                @test isfile(joinpath(dir, "sp.pdf"))
            end
        end
    end

    @testset "Formatting edge cases, standalone helpers & localization (2.4)" begin
        st = ReportFun.ReportStore()

        # Chi-square effect sizes (V, phi, w)
        report!(st, "chi.v"; chisq = 8.41, df = 2, p = 0.015, n = 80, V = 0.324)
        report!(st, "chi.phi"; chisq = 5.12, df = 1, p = 0.024, phi = 0.253)
        report!(st, "chi.w"; chisq = 12.0, df = 3, p = 0.007, w = 0.412)
        @test report(st, "chi.v"; target = :latex) == "\$\\chi^{2}(2, N = 80) = 8.41\$, \$p = .015\$, \$V = .32\$"
        @test report(st, "chi.phi"; target = :latex) == "\$\\chi^{2}(1) = 5.12\$, \$p = .024\$, \$\\phi = .25\$"
        @test report(st, "chi.w"; target = :latex) == "\$\\chi^{2}(3) = 12.00\$, \$p = .007\$, \$w = 0.41\$"

        # Kendall's tau + show_ci on correlation
        report!(st, "cor.tau"; tau = 0.423, p = 0.003, ci = (0.18, 0.62), show_ci = true)
        @test report(st, "cor.tau"; target = :latex) == "\$\\tau = .42\$, \$p = .003\$, 95\\% CI \$[.18, .62]\$"
        @test report(st, "cor.tau.tau"; target = :text) == ".42"

        # Effect-size CIs on ANOVA (90% CI) & t-test (95% CI) + show_ci on t-test & regression
        report!(st, "aov.ci"; F = 18.2, df = (1, 29), p = 0.0002, etap2 = 0.386, es_ci = (0.162, 0.561), es_ci_level = 0.90)
        @test report(st, "aov.ci"; target = :latex) ==
              "\$F(1, 29) = 18.20\$, \$p < .001\$, \$\\eta_{p}^{2} = .386\$, 90\\% CI \$[.162, .561]\$"

        report!(st, "tt.ci"; t = 3.50, df = 29, p = 0.0015, dz = 0.64, es_ci = (0.24, 1.03),
                diff = 12.4, ci = (5.2, 19.6), show_ci = true, unit = "ms", digits = 1)
        @test report(st, "tt.ci"; target = :text) ==
              "t(29) = 3.50, p = .002, dz = 0.64, 95% CI [0.24, 1.03], 95% CI [5.2, 19.6 ms]"

        # Descriptives: M ± SD, M ± SE, and quartiles (Q1, Q3)
        report!(st, "d.pm"; mean = 524.1, sd = 17.5, sem = 3.2, unit = "ms", digits = 1, display = :m_pm_sd)
        @test report(st, "d.pm"; target = :latex) == "\$524.1 \\pm 17.5\\,\\text{ms}\$"
        @test report(st, "d.pm"; target = :text) == "524.1 ± 17.5 ms"
        @test report(st, "d.pm.m_pm_se"; target = :text) == "524.1 ± 3.2 ms"

        report!(st, "d.q"; median = 5.0, quartiles = (3.0, 7.0), unit = "ms", digits = 1)
        @test report(st, "d.q"; target = :latex) == "\$\\mathit{Mdn} = 5.0\\,\\text{ms}\$, \$\\text{IQR} = 3.0\\text{--}7.0\\,\\text{ms}\$"
        @test report(st, "d.q"; target = :text) == "Mdn = 5.0 ms, IQR = 3.0–7.0 ms"
        @test report(st, "d.q.mdn_quartiles_cell"; target = :text) == "5.0 (3.0–7.0)"

        # Extreme Bayes factors: scientific notation (default bf_exact = true) vs threshold clamping (bf_exact = false)
        report!(st, "bf.huge"; bf10 = 4.2e8)
        report!(st, "bf.tiny"; bf01 = 0.0003)
        @test report(st, "bf.huge"; target = :latex) == "\$\\mathit{BF}_{10} = 4.20 \\times 10^{8}\$"
        @test report(st, "bf.tiny"; target = :latex) == "\$\\mathit{BF}_{01} = 3.00 \\times 10^{-4}\$"
        @test report(st, "bf.huge"; style = APA7(bf_exact = false), target = :latex) == "\$\\mathit{BF}_{10} > 1{,}000\$"
        @test report(st, "bf.tiny"; style = APA7(bf_exact = false), target = :latex) == "\$\\mathit{BF}_{01} < 0.01\$"

        # Regression: standardized beta, show_ci, HR/IRR/RR & Poisson LogLink auto-IRR
        report!(st, "reg.std"; b = 0.42, se = 0.11, t = 3.82, df = 48, p = 0.0004, ci = (0.20, 0.64),
                standardized = true, show_ci = true)
        @test report(st, "reg.std"; target = :latex) ==
              "\$\\beta = 0.42\$, 95\\% CI \$[0.20, 0.64]\$, \$\\mathit{SE} = 0.11\$, \$t(48) = 3.82\$, \$p < .001\$"
        @test report(st, "reg.std.beta_str"; target = :text) == "beta = 0.42"

        report!(st, "reg.hr"; b = 0.693, se = 0.20, z = 3.47, p = 0.0005, ci = (0.30, 1.09),
                exp_ratio = true, exp_label = :HR, show_exp = true)
        @test startswith(report(st, "reg.hr"; target = :latex), "\$\\text{HR} = 2.00\$, 95\\% CI ")
        @test haskey(st, "reg.hr.hr_str") && haskey(st, "reg.hr.exp_str")

        rng = MersenneTwister(55)
        df_pois = DataFrame(x = randn(rng, 60), y = [rand(rng) < 0.5 ? 1 : (rand(rng) < 0.5 ? 2 : 4) for _ in 1:60])
        pois_fit = glm(@formula(y ~ 1 + x), df_pois, Poisson(), LogLink())
        pois_fit |> report!(st, "pois")
        @test haskey(st, "pois.x.irr") && haskey(st, "pois.x.irr_str")
        @test occursin("\\text{IRR}", render_table(ReportTable(pois_fit); target = :latex))

        # CI unit placement (:inside, :outside, :both)
        @test ReportFun.format_ci(1.99, 4.81, APA7(ci_unit_position = :inside); unit = "ms") == "95% CI [1.99, 4.81 ms]"
        @test ReportFun.format_ci(1.99, 4.81, APA7(ci_unit_position = :outside); unit = "ms") == "95% CI [1.99, 4.81] ms"
        @test ReportFun.format_ci(1.99, 4.81, APA7(ci_unit_position = :both); unit = "ms") == "95% CI [1.99 ms, 4.81 ms]"
        @test ReportFun.format_ci(1.99, 4.81, APA7(ci_unit_position = :outside); unit = "ms", target = :latex) ==
              "95\\% CI \$[1.99, 4.81]\\,\\text{ms}\$"

        # Standalone format_num, format_ci, format_stat
        @test ReportFun.format_num(1234.56; digits = 1, unit = "ms") == "1,234.6 ms"
        @test ReportFun.format_num(0.048; digits = 3, bounded = true) == ".048"
        @test ReportFun.format_stat(; F = 12.3, df = (1, 29), p = 0.001, etap2 = 0.30, target = :latex) ==
              "\$F(1, 29) = 12.30\$, \$p = .001\$, \$\\eta_{p}^{2} = .300\$"
        @test startswith(ReportFun.format_stat((t = 2.5, df = 20, p = 0.021); style = Nature()), "t(20) = 2.50, p = 0.021")

        # Localization (German APA) + JSON style round-trip
        de = APA7(decimal_mark = ",", ci_sep = "; ", ci_label = "-KI", note_label = "Anmerkung.")
        @test ReportFun.format_num(1234.56, de; digits = 2) == "1.234,56"
        @test ReportFun.format_num(1234.56, de; digits = 2, target = :latex) == "1.234{,}56"
        @test format_p(0.048, de; target = :text) == "p = ,048"
        @test format_p(0.048, de; target = :latex) == "\$p = {,}048\$"
        @test ReportFun.format_ci(1.25, 3.75, de; target = :text) == "95%-KI [1,25; 3,75]"
        t_de = ReportTable("de_tbl", ["Faktor", :p], [["A", ReportFun._num_cell(0.032; is_p = true)]]; note = "Test.")
        @test occursin("\\textit{Anmerkung.} Test.", render_table(t_de; style = de, target = :latex))
        @test occursin("Anmerkung. Test.", render_table(t_de; style = de, target = :text))
        @test occursin("<em>Anmerkung.</em> Test.", render_table(t_de; style = de, target = :html))
        mktempdir() do dir
            jp = joinpath(dir, "de.json")
            s_de = ReportFun.ReportStore(jp; source = "de", style = de)
            report!(s_de, "m"; mean = 1234.56, sd = 12.3)
            ReportFun.save!(s_de)
            s_de2 = ReportFun.load_store(jp)
            @test ReportFun.style_config(s_de2.style) == ReportFun.style_config(de)
            @test report(s_de2, "m"; target = :text) == "M = 1.234,56, SD = 12,30"
        end
    end

    @testset "Workflow: overwrite warnings, check_manuscript, render_project, diff_store & flatten (3.1–3.4)" begin
        ReportFun.reset_session!()
        mktempdir() do dir
            jp = joinpath(dir, "stats.json")

            # 3.1 Cross-script overwrite warning (entries and tables; opt-out with warn_overwrite = false)
            s1 = ReportFun.ReportStore(jp; source = "script_a")
            report!(s1, "shared.k", 10)
            report!(s1, "shared_t", ReportTable(["A"], [[1]]))
            ReportFun.save!(s1)

            s2 = ReportFun.ReportStore(jp; source = "script_b")
            @test_logs (:warn, r"previously recorded by source \"script_a\"") report!(s2, "shared.k", 20)
            @test_logs (:warn, r"table 'shared_t'.*script_a") report!(s2, "shared_t", ReportTable(["A"], [[2]]))

            s3 = ReportFun.ReportStore(jp; source = "script_b", warn_overwrite = false)
            @test_logs report!(s3, "shared.k", 30)

            # Build a complete project with ReportFun.toml + LaTeX, Typst, Quarto manuscripts
            pdir = joinpath(dir, "proj")
            mdir = joinpath(pdir, "manuscript")
            sdir = joinpath(mdir, "sections")
            mkpath(sdir)
            write(joinpath(pdir, "ReportFun.toml"), """
            store = "manuscript/stats.json"
            style = "APA7"
            latex = "manuscript/stats.tex"
            tables_dir = "manuscript/tables"
            typst = "manuscript/rep.typ"
            quarto = "manuscript"
            """)
            proj_json = joinpath(mdir, "stats.json")
            stp = ReportFun.ReportStore(proj_json; source = "analysis", style = APA7())
            report!(stp, "n_subj", 30)
            report!(stp, "aov.cond"; F = 24.5, df = (1, 29), p = 0.0002, etap2 = 0.458)
            report!(stp, "aov.int"; F = 1.2, df = (1, 29), p = 0.282, etap2 = 0.040)
            report!(stp, "unused.metric", 99)
            report!(stp, "anova", ReportTable(
                ["Effect", :F => (1, 29), :p, :etap2],
                [
                    ["Condition", ReportRef("aov.cond.F"), ReportRef("aov.cond.p"), ReportRef("aov.cond.es")],
                    ["Interaction", ReportRef("aov.int.F"), ReportRef("aov.int.p"), ReportRef("aov.int.es")],
                ];
                caption = "ANOVA Summary",
                label = "tbl-anova",
            ))
            report!(stp, "unused_tbl", ReportTable(["X"], [[1]]))
            ReportFun.save!(stp)
            ReportFun.export_latex(stp, joinpath(mdir, "stats.tex"); tables_dir = joinpath(mdir, "tables"))
            ReportFun.export_typst(stp, joinpath(mdir, "rep.typ"))
            ReportFun.export_quarto(stp, mdir)

            # 3.1 check_manuscript across .tex (with \input), .typ (with #include + comments), .qmd (with code fence/comments)
            write(joinpath(sdir, "results.tex"), """
            Across \\rep{n_subj} participants, \\rep{aov.cond} (Table~\\ref{tbl-anova}).
            % \\rep{commented.missing}
            \\rep{table:anova}
            """)
            write(joinpath(mdir, "paper.tex"), """
            \\documentclass{article}
            \\input{stats}
            \\begin{document}
            \\input{sections/results}
            \\end{document}
            """)
            aud_tex = check_manuscript(joinpath(mdir, "paper.tex"))
            @test aud_tex.ok
            @test length(aud_tex.files) == 2
            @test isempty(aud_tex.missing_keys)
            @test aud_tex.unused_entries == ["unused.metric"] # aov.int used via table:anova ReportRef!
            @test aud_tex.unused_tables == ["unused_tbl"]
            @test occursin("ManuscriptAudit: OK", sprint(show, MIME("text/plain"), aud_tex))

            # Typo detection + Levenshtein suggestions + strict = true
            write(joinpath(mdir, "bad.tex"), "Effect: \\rep{aov.con} and \\rep{table:anva}.\n")
            aud_bad = check_manuscript(joinpath(mdir, "bad.tex"); store = proj_json)
            @test !aud_bad.ok
            @test length(aud_bad.missing_keys) == 2
            @test "aov.cond" in aud_bad.missing_keys[1].suggestions
            @test "table:anova" in aud_bad.missing_keys[2].suggestions
            @test_throws KeyError check_manuscript(joinpath(mdir, "bad.tex"); store = proj_json, strict = true)

            # Broken ReportRef inside a referenced table is caught
            st_broken = ReportFun.load_store(proj_json)
            report!(st_broken, "broken_tbl", ReportTable(["A"], [[ReportRef("aov.missing_ref")]]))
            write(joinpath(mdir, "broken_t.tex"), "\\rep{table:broken_tbl}\n")
            aud_bt = check_manuscript(joinpath(mdir, "broken_t.tex"); store = st_broken)
            @test !aud_bt.ok && any(m -> m.key == "aov.missing_ref" && m.file == "table:broken_tbl", aud_bt.missing_keys)

            # Typst manuscript with #include, comments, backticks, #rep, #rep-table, #rep-raw
            write(joinpath(sdir, "part.typ"), """
            N = #rep("n_subj"), effect: #rep("aov.cond").
            Raw F: #str(rep-raw("aov.cond").at("F")).
            // #rep("ignored.line.comment")
            /* #rep("ignored.block.comment") */
            `#rep("ignored.inline.code")`
            #rep-table("anova")
            """)
            write(joinpath(mdir, "paper.typ"), """
            #import "rep.typ": rep, rep-table, rep-raw
            = Results
            #include "sections/part.typ"
            """)
            aud_typ = check_manuscript(joinpath(mdir, "paper.typ"); store = proj_json)
            @test aud_typ.ok && length(aud_typ.files) == 2
            @test aud_typ.unused_entries == ["unused.metric"]

            # Quarto manuscript with YAML, fenced code block, HTML comment, 1-arg and 2-arg shortcodes
            write(joinpath(mdir, "paper.qmd"), """
            ---
            title: "Audit & Flatten Test"
            reportfun-stats: stats.rendered.json
            ---

            Across {{< rep n_subj >}} participants: {{< rep aov.cond >}} (p = {{< rep aov.cond p >}}).

            <!-- {{< rep ignored.html.comment >}} -->
            ```markdown
            {{< rep ignored.code.fence >}}
            ```
            Inline `{{< rep ignored.inline >}}`.

            {{< rep table:anova >}}
            """)
            aud_qmd = check_manuscript(joinpath(mdir, "paper.qmd"); store = proj_json)
            @test aud_qmd.ok && aud_qmd.unused_entries == ["unused.metric"]

            # Directory scan skips generated stats.tex, rep.typ, and _extensions/
            rm(joinpath(mdir, "bad.tex"))
            rm(joinpath(mdir, "broken_t.tex"))
            aud_dir = check_manuscript(mdir)
            @test aud_dir.ok && all(f -> !endswith(f, "stats.tex") && !endswith(f, "rep.typ"), aud_dir.files)

            # 3.2 render_project: instant restyle APA7 -> Nature without re-running analysis
            res_nat = render_project(pdir; style = Nature())
            @test res_nat.style isa Nature
            @test occursin("2.00 \\times 10^{-4}", read(joinpath(mdir, "stats.tex"), String))
            @test occursin("0.46", read(joinpath(mdir, "stats.tex"), String)) # Nature eta_digits = 2, leading zero
            @test occursin("style: nature", read(joinpath(mdir, "rep.typ"), String))
            # Direct JSON path mode also works
            res_lan = render_project(proj_json; style = Lancet(), latex = joinpath(mdir, "stats_lancet.tex"))
            @test occursin("\$P < 0.001\$", read(joinpath(mdir, "stats_lancet.tex"), String))
            # Restore APA7 via ReportFun.toml
            render_project(pdir)
            @test occursin("\$p < .001\$", read(joinpath(mdir, "stats.tex"), String))

            # 3.3 diff_store: added, removed, changed, significance crossing, unchanged, table changes
            st_old = ReportFun.load_store(proj_json)
            st_new = ReportFun.load_store(proj_json)
            @test isempty(diff_store(st_old, st_new))
            report!(st_new, "aov.int"; F = 5.12, df = (1, 29), p = 0.031, etap2 = 0.150) # crossed α = 0.05!
            report!(st_new, "new.key", 42)
            delete!(st_new, "unused.metric")
            report!(st_new, "extra_tbl", ReportTable(["Y"], [[9]]))

            d = diff_store(st_old, st_new)
            @test !isempty(d)
            @test d.added == ["new.key"]
            @test d.removed == ["unused.metric"]
            @test length(d.changed) == 1 && d.changed[1].key == "aov.int" && d.changed[1].sig_changed
            @test d.tables_added == ["extra_tbl"]
            @test "anova" in d.tables_changed # table:anova references aov.int!
            @test d.unchanged_count == 2
            shown_d = sprint(show, MIME("text/plain"), d)
            @test occursin("crossed", shown_d) && occursin("+ new.key", shown_d) && occursin("- unused.metric", shown_d)

            # 3.4 flatten_typst & flatten_quarto (standalone compile in isolated temp dir with NO stats.json/rep.typ/_extensions)
            flat_dir = joinpath(dir, "submission")
            mkpath(flat_dir)
            flat_typ = flatten_typst(
                joinpath(mdir, "paper.typ"), proj_json;
                output_typ = joinpath(flat_dir, "paper_flat.typ"),
                inline_includes = true,
            )
            @test !occursin("#import \"rep.typ\"", flat_typ)
            @test !occursin("#rep(\"aov.cond\")", flat_typ)
            @test occursin("// #rep(\"ignored.line.comment\")", flat_typ)
            @test occursin("/* #rep(\"ignored.block.comment\") */", flat_typ)
            @test occursin("`#rep(\"ignored.inline.code\")`", flat_typ)
            @test occursin("24.50", flat_typ)

            flat_qmd = flatten_quarto(
                joinpath(mdir, "paper.qmd"), proj_json;
                output_qmd = joinpath(flat_dir, "paper_flat.qmd"),
            )
            @test !occursin("reportfun-stats", flat_qmd)
            @test !occursin("{{< rep aov.cond >}}", flat_qmd)
            @test occursin("{{< rep ignored.code.fence >}}", flat_qmd)
            @test occursin("{{< rep ignored.html.comment >}}", flat_qmd)
            @test occursin("{{< rep ignored.inline >}}", flat_qmd)
            @test occursin("*F*(1, 29) = 24.50", flat_qmd)

            # Strict missing key error for flatten_typst & flatten_quarto
            write(joinpath(mdir, "miss.typ"), "#rep(\"does.not.exist\")\n")
            write(joinpath(mdir, "miss.qmd"), "{{< rep does.not.exist >}}\n")
            @test_throws KeyError flatten_typst(joinpath(mdir, "miss.typ"), proj_json)
            @test_throws KeyError flatten_quarto(joinpath(mdir, "miss.qmd"), proj_json)

            if HAS_QUARTO
                # Compile flattened Typst standalone (zero stats.json or rep.typ in flat_dir!)
                run(pipeline(Cmd(`quarto typst compile paper_flat.typ paper_flat.pdf`; dir = flat_dir); stdout = devnull))
                @test isfile(joinpath(flat_dir, "paper_flat.pdf"))
                if HAS_PDFTOTEXT
                    txt = pdf_text(joinpath(flat_dir, "paper_flat.pdf"))
                    @test occursin("24.50", txt) && occursin("Raw F: 24.5", txt) && occursin("ANOVA Summary", txt) && !occursin("??", txt)
                end

                # Render flattened Quarto standalone (zero _extensions or stats.json in flat_dir!)
                run(pipeline(Cmd(`quarto render paper_flat.qmd --to html --quiet`; dir = flat_dir); stdout = devnull))
                html = read(joinpath(flat_dir, "paper_flat.html"), String)
                @test occursin("24.50", html) && occursin("ANOVA Summary", html) && !occursin("??", html)
            end
        end
        ReportFun.reset_session!()
    end

    @testset "Extensions expansion, StatsBase, Effects & Bayesian posteriors (4.1–4.2)" begin
        rng = MersenneTwister(2026)
        st = ReportFun.ReportStore()

        # ── 4.1 MixedModels: include_fit, warn_singular, LikelihoodRatioTest, VarCorr ──
        df_mm = DataFrame(
            g = repeat(1:12, 8),
            x1 = randn(rng, 96),
            x2 = randn(rng, 96),
        )
        g_eff = randn(rng, 12)
        df_mm.y = 1.0 .+ 0.9 .* df_mm.x1 .+ 0.5 .* df_mm.x2 .+ [0.6 * g_eff[g] for g in df_mm.g] .+ 0.4 .* randn(rng, 96)
        df_mm.b = df_mm.y .> 1.0

        mm0 = fit(MixedModel, @formula(y ~ 1 + (1 | g)), df_mm; progress = false)
        mm1 = fit(MixedModel, @formula(y ~ 1 + x1 + (1 | g)), df_mm; progress = false)
        mm2 = fit(MixedModel, @formula(y ~ 1 + x1 + x2 + (1 | g)), df_mm; progress = false)

        # include_fit records n_obs, aic, bic, loglik, deviance, n_groups.<factor>
        mm1 |> report!(st, "mm1"; include_fit = true, warn_singular = false)
        @test report(st, "mm1.n_obs") == "96"
        @test report(st, "mm1.n_groups.g") == "12"
        @test haskey(st, "mm1.aic") && haskey(st, "mm1.bic") && haskey(st, "mm1.loglik") && haskey(st, "mm1.deviance")

        # warn_singular = true (default) warns on a singular fit; warn_singular = false suppresses
        df_sing = DataFrame(g = repeat(1:6, 4), x1 = randn(rng, 24), x2 = randn(rng, 24))
        df_sing.y = 1.0 .+ 0.5 .* df_sing.x1 .+ 0.01 .* randn(rng, 24)
        mm_sing = fit(MixedModel, @formula(y ~ 1 + x1 + x2 + (1 + x1 + x2 | g)), df_sing; progress = false)
        @test MixedModels.issingular(mm_sing)
        @test_logs (:warn, r"singular") report!(st, "mm_sing", mm_sing)
        @test_logs report!(st, "mm_sing_quiet", mm_sing; warn_singular = false)

        # LikelihoodRatioTest (2 models & 3 models + ReportTable)
        lrt2 = MixedModels.likelihoodratiotest(mm0, mm1) |> report!(st, "mm_lrt2"; table = true)
        @test lrt2 isa MixedModels.LikelihoodRatioTest
        @test startswith(report(st, "mm_lrt2"; target = :latex), "\$\\chi^{2}(1, N = 96)")
        @test haskey(st.tables, "mm_lrt2")
        lrt2_tex = render_table(st, "mm_lrt2"; target = :latex)
        @test occursin("Model 1", lrt2_tex) && occursin("Model 2", lrt2_tex) && occursin("\\chi^{2}", lrt2_tex)

        lrt3 = MixedModels.likelihoodratiotest(mm0, mm1, mm2) |>
               report!(st, "mm_lrt3"; names = ["add_x1", "add_x2"])
        @test haskey(st, "mm_lrt3.add_x1") && haskey(st, "mm_lrt3.add_x2")
        report!(st, "mm_lrt3_step2", lrt3; comparison = 2)
        @test report(st, "mm_lrt3_step2") == report(st, "mm_lrt3.add_x2")
        tbl_lrt3 = ReportTable("lrt3_tbl", lrt3; model_names = :formulas, include_stars = :column)
        lrt3_txt = render_table(tbl_lrt3; target = :text)
        @test occursin("y ~ 1 + x1 + x2", lrt3_txt) && occursin("N = 96", lrt3_txt)

        # VarCorr (correlated random slopes + 3-term spanner + zerocorr + ReportTable)
        mm_slope = fit(MixedModel, @formula(y ~ 1 + x1 + (1 + x1 | g)), df_mm; progress = false)
        vc_slope = VarCorr(mm_slope) |> report!(st, "vc_slope"; unit = "ms", table = true)
        @test vc_slope isa MixedModels.VarCorr
        @test haskey(st, "vc_slope.g.intercept") && haskey(st, "vc_slope.g.x1") && haskey(st, "vc_slope.residual")
        @test occursin("SD = ", report(st, "vc_slope.g.intercept"; target = :text))
        @test occursin("ms", report(st, "vc_slope.residual"; target = :text))
        @test haskey(st, "vc_slope.g.corr_intercept_x1")
        @test haskey(st.tables, "vc_slope")
        vc_tex = render_table(st, "vc_slope"; target = :latex)
        @test occursin("Variance", vc_tex) && occursin("Corr.", vc_tex) && occursin("Residual", vc_tex)

        # 3 random-effect terms -> multi-column Corr. spanner
        tbl_vc3 = ReportTable("vc3", VarCorr(mm_sing); group_map = Dict("g" => "Participant"))
        @test length(tbl_vc3.spanners) == 1 && first(tbl_vc3.spanners[1]) == "Corr."
        @test occursin("Participant", render_table(tbl_vc3; target = :text))

        # zerocorr omits correlation column & correlation keys
        mm_zc = fit(MixedModel, @formula(y ~ 1 + x1 + zerocorr(1 + x1 | g)), df_mm; progress = false)
        VarCorr(mm_zc) |> report!(st, "vc_zc"; table = true)
        @test !haskey(st, "vc_zc.g.corr_intercept_x1")
        @test !occursin("Corr.", render_table(st, "vc_zc"; target = :text))

        # ── 4.1 GLM & StatsModels: include_fit, SingleFTestResult, FTestResult, LRTestResult ──
        ols0 = lm(@formula(y ~ 1), df_mm)
        ols1 = lm(@formula(y ~ 1 + x1), df_mm) |> report!(st, "ols1"; include_fit = true)
        ols2 = lm(@formula(y ~ 1 + x1 + x2), df_mm)
        @test report(st, "ols1.n_obs") == "96"
        @test haskey(st, "ols1.aic") && haskey(st, "ols1.bic") && haskey(st, "ols1.deviance") && haskey(st, "ols1.loglik")
        @test startswith(report(st, "ols1.f_test"; target = :text), "F(1, 94) = ")

        ft1 = GLM.ftest(ols1.model) |> report!(st, "ft_single")
        @test ft1 isa GLM.SingleFTestResult
        @test report(st, "ft_single") == report(st, "ols1.f_test")

        ft3 = GLM.ftest(ols0.model, ols1.model, ols2.model) |>
              report!(st, "ft_multi"; table = true, table_kwargs = (; model_names = ["Null", "M1", "M2"], include_stars = :attach))
        @test ft3 isa GLM.FTestResult
        @test startswith(report(st, "ft_multi.m2_vs_m1"; target = :text), "F(1, 94) = ")
        @test startswith(report(st, "ft_multi.m3_vs_m2"; target = :text), "F(1, 93) = ")
        report!(st, "ft_step2", ft3; comparison = 2)
        @test report(st, "ft_step2") == report(st, "ft_multi.m3_vs_m2")
        ft_tex = render_table(st, "ft_multi"; target = :latex)
        @test occursin("Null", ft_tex) && occursin("\\Delta", ft_tex) && occursin("R^{2}", ft_tex)

        glm0 = glm(@formula(b ~ 1), df_mm, Bernoulli(), LogitLink())
        glm1 = glm(@formula(b ~ 1 + x1), df_mm, Bernoulli(), LogitLink()) |> report!(st, "glm1"; include_fit = true)
        glm2 = glm(@formula(b ~ 1 + x1 + x2), df_mm, Bernoulli(), LogitLink())
        @test report(st, "glm1.n_obs") == "96" && haskey(st, "glm1.deviance") && !haskey(st, "glm1.f_test")

        glrt2 = StatsModels.lrtest(glm0, glm1) |> report!(st, "glm_lrt2"; table = true)
        @test glrt2 isa StatsModels.LRTestResult
        @test startswith(report(st, "glm_lrt2"; target = :latex), "\$\\chi^{2}(1, N = 96)")
        @test haskey(st.tables, "glm_lrt2")
        glrt3 = StatsModels.lrtest(glm0, glm1, glm2) |> report!(st, "glm_lrt3"; names = ["step1", "step2"])
        @test haskey(st, "glm_lrt3.step1") && haskey(st, "glm_lrt3.step2")
        @test occursin("Deviance", render_table(ReportTable(glrt3); target = :text))

        # ── 4.1 HypothesisTests: 10 additional test families ──
        g1, g2, g3 = randn(rng, 25), randn(rng, 25) .+ 0.8, 2.0 .* randn(rng, 25) .+ 1.5
        FisherExactTest(10, 2, 3, 12) |> report!(st, "ht.fisher")
        @test occursin("OR = ", report(st, "ht.fisher"; target = :text))
        @test occursin("95% CI", report(st, "ht.fisher"; target = :text))
        @test haskey(st, "ht.fisher.ci") && haskey(st, "ht.fisher.p")
        # Zero cell -> Inf OR, half-infinite CI safely omitted
        FisherExactTest(10, 0, 3, 12) |> report!(st, "ht.fisher_inf")
        @test occursin("∞", report(st, "ht.fisher_inf"; target = :text))
        @test !haskey(st, "ht.fisher_inf.ci")

        OneWayANOVATest(g1, g2, g3) |> report!(st, "ht.owa")
        @test startswith(report(st, "ht.owa"; target = :text), "F(2, 72) = ")
        @test report(st, "ht.owa.n") == "75"
        LeveneTest(g1, g2, g3) |> report!(st, "ht.lev")
        @test startswith(report(st, "ht.lev"; target = :text), "F(2, 72) = ")
        BrownForsytheTest(g1, g2) |> report!(st, "ht.bf")
        @test startswith(report(st, "ht.bf"; target = :text), "F(1, 48) = ")
        FlignerKilleenTest(g1, g2) |> report!(st, "ht.fk")
        @test startswith(report(st, "ht.fk"; target = :latex), "\$\\chi^{2}(1, N = 50)")
        VarianceFTest(g1, g3) |> report!(st, "ht.vf")
        @test startswith(report(st, "ht.vf"; target = :text), "F(24, 24) = ")
        BartlettTest(randn(rng, 15, 2), randn(rng, 18, 2)) |> report!(st, "ht.bart")
        @test startswith(report(st, "ht.bart"; target = :latex), "\$\\chi^{2}(3, N = 33)")

        ShapiroWilkTest(g1) |> report!(st, "ht.sw")
        @test startswith(report(st, "ht.sw"; target = :latex), "\$W = .")
        @test report(st, "ht.sw.W") == report(st, "ht.sw.W_sw")
        ExactOneSampleKSTest(g1, HypothesisTests.Normal(0, 1)) |> report!(st, "ht.ks1")
        ApproximateTwoSampleKSTest(g1, g2) |> report!(st, "ht.ks2")
        @test startswith(report(st, "ht.ks1"; target = :latex), "\$D = .")
        @test startswith(report(st, "ht.ks2"; target = :text), "D = .")

        SignTest(g2, 0.0) |> report!(st, "ht.sign")
        @test occursin("/25 (", report(st, "ht.sign"; target = :text)) && haskey(st, "ht.sign.p_str")

        OneSampleZTest(g2, 0.0) |> report!(st, "ht.z1"; unit = "ms", show_ci = true)
        EqualVarianceZTest(g1, g2) |> report!(st, "ht.z2")
        UnequalVarianceZTest(g1, g3) |> report!(st, "ht.z3")
        z1_txt = report(st, "ht.z1"; target = :text)
        @test startswith(z1_txt, "z = ") && occursin("95% CI", z1_txt) && occursin("ms]", z1_txt)
        @test !occursin("ms, p", z1_txt) # unit attaches to CI/diff, never to z!
        @test haskey(st, "ht.z1.diff") && haskey(st, "ht.z1.se") && haskey(st, "ht.z2.ci") && haskey(st, "ht.z3.z")

        JarqueBeraTest(g1) |> report!(st, "ht.jb")
        @test startswith(report(st, "ht.jb"; target = :latex), "\$\\text{JB}(2) = ")
        OneSampleADTest(g1, HypothesisTests.Normal(0, 1)) |> report!(st, "ht.ad")
        @test startswith(report(st, "ht.ad"; target = :latex), "\$A^{2} = ")
        @test startswith(report(st, "ht.ad"; target = :typst), "\$A^2 = ")
        @test startswith(report(st, "ht.ad"; target = :html), "<i>A</i><sup>2</sup> = ")

        # ── 4.2 StatsBase.SummaryStats ──
        ss = StatsBase.summarystats([10.0, 12.0, 14.0, 16.0, 20.0, missing]) |>
             report!(st, "sb.rt"; unit = "ms", digits = 1)
        @test ss isa StatsBase.SummaryStats
        @test report(st, "sb.rt.n") == "5"
        @test report(st, "sb.rt.m"; target = :text) == "14.4 ms"
        @test report(st, "sb.rt.mdn"; target = :text) == "14.0"
        @test report(st, "sb.rt.q1") == "12.0" && report(st, "sb.rt.q3") == "16.0" && report(st, "sb.rt.iqr") == "4.0"
        @test report(st, "sb.rt.range"; target = :text) == "10.0–20.0"
        StatsBase.summarystats([10.0, 12.0, 14.0, 16.0, 20.0]) |>
            report!(st, "sb.mdn"; display = :mdn_quartiles, unit = "ms", digits = 1)
        @test occursin("Mdn = 14.0 ms, IQR = 12.0–16.0 ms", report(st, "sb.mdn"; target = :text))

        # ── 4.2 Effects.jl DataFrame auto-detection (emmeans & empairs) ──
        eff_em = DataFrame(
            cond = ["Control", "Treatment"],
            rt = [510.4, 482.1],
            err = [11.2, 10.5],
            lower = [488.4, 461.5],
            upper = [532.4, 502.7],
        )
        eff_em |> report!(st, "eff.em"; key_cols = :cond, unit = "ms", digits = 1)
        @test report(st, "eff.em.control.m"; target = :text) == "510.4 ms"
        @test report(st, "eff.em.control.sem") == "11.2"
        @test occursin("95% CI [488.4, 532.4 ms]", report(st, "eff.em.control.ci_str"; target = :text))

        eff_pw_t = DataFrame(
            cond = ["Control > Treatment"],
            rt = [28.3],
            err = [6.4],
            dof = [29.0],
            t = [4.42],
            var"Pr(>|t|)" = [0.00012],
            lower = [15.2],
            upper = [41.4],
        )
        eff_pw_t |> report!(st, "eff.pw_t"; key_cols = :cond, unit = "ms", digits = 1, table = true)
        @test startswith(report(st, "eff.pw_t.control_vs_treatment"; target = :text), "t(29) = 4.42, p < .001")
        @test report(st, "eff.pw_t.control_vs_treatment.diff"; target = :text) == "28.3 ms"
        @test haskey(st.tables, "eff.pw_t")

        eff_pw_z = DataFrame(
            cond = ["Control > Treatment"],
            rt = [28.3],
            err = [6.4],
            dof = [Inf],
            t = [4.42],
            var"Pr(>|t|)" = [0.00001],
            lower = [15.8],
            upper = [40.8],
        )
        eff_pw_z |> report!(st, "eff.pw_z"; key_cols = :cond, unit = "ms", digits = 1)
        @test occursin("z = 4.42", report(st, "eff.pw_z.control_vs_treatment"; target = :text))
        @test report(st, "eff.pw_z.control_vs_treatment.b"; target = :text) == "28.3 ms"

        # ── 4.2 Bayesian :posterior entry kind ──
        report!(
            st, "post.hdi";
            median = 0.423, hdi = (0.181, 0.669), interval_level = 0.89,
            pd = 0.996, rope = 0.012, rhat = 1.001, ess = 3420,
            show_rope = true, unit = "ms", signed = true,
        )
        @test report(st, "post.hdi"; target = :text) == "Mdn = +0.42 ms, 89% HDI [+0.18, +0.67 ms], pd = 99.6%, ROPE = 1.2%"
        @test occursin("\\mathit{Mdn} = +0.42\\,\\text{ms}", report(st, "post.hdi"; target = :latex))
        @test occursin("89\\% HDI \$[+0.18, +0.67\\,\\text{ms}]\$", report(st, "post.hdi"; target = :latex))
        @test occursin("\\mathit{pd} = 99.6\\%", report(st, "post.hdi"; target = :latex))
        @test occursin("\\text{ROPE} = 1.2\\%", report(st, "post.hdi"; target = :latex))
        @test report(st, "post.hdi.rhat_str"; target = :latex) == "\$\\hat{R} = 1.001\$"
        @test report(st, "post.hdi.rhat_str"; target = :typst) == "\$hat(R) = 1.001\$"
        @test report(st, "post.hdi.ess_str"; target = :text) == "ESS = 3,420"

        # CrI + mean + show_pd = false + show_rhat + show_ess + NamedTuple pipe
        (mean = -1.25, cri = (-2.10, -0.40), pd = 0.992, rhat = 1.000, ess = 4100) |>
            report!(st, "post.cri"; show_pd = false, show_rhat = true, show_ess = true)
        cri_txt = report(st, "post.cri"; target = :text)
        @test occursin("M = −1.25, 95% CrI [−2.10, −0.40], Rhat = 1.000, ESS = 4,100", cri_txt)
        @test !occursin("pd =", cri_txt)
        @test report(st, "post.cri.pd"; target = :text) == "99.2%"
        # Strict [0, 1] proportion validation for pd and rope (no silent percentage guessing)
        @test_throws ArgumentError report!(st, "post.bad_pd"; median = 0.1, pd = 99.2)
        @test_throws ArgumentError report!(st, "post.bad_rope"; median = 0.1, rope = 1.5)
        @test_throws ArgumentError report!(st, "post.neg_rope"; median = 0.1, rope = -0.1)

        # Contrast DataFrame with explicit :z and Pr(>|z|) columns
        eff_pw_zcol = DataFrame(
            cond = ["A > B"],
            est = [1.20],
            SE = [0.35],
            z = [3.43],
            var"Pr(>|z|)" = [0.0006],
        )
        eff_pw_zcol |> report!(st, "eff.pw_zcol"; key_cols = :cond)
        @test occursin("z = 3.43", report(st, "eff.pw_zcol.a_vs_b"; target = :text))
        @test occursin("p < .001", report(st, "eff.pw_zcol.a_vs_b"; target = :text))

        # BinomialTest tail kwarg
        BinomialTest(34, 47) |> report!(st, "ht.binom_r"; tail = :right)
        BinomialTest(34, 47) |> report!(st, "ht.binom_b"; tail = :both)
        @test st.entries["ht.binom_r"].raw["p"] < st.entries["ht.binom_b"].raw["p"]

        # GLMM include_fit & reversed-order LRT signed Δdf in table vs positive df in chisq
        glmm_mm = fit(MixedModel, @formula(b ~ 1 + x1 + (1 | g)), df_mm, Bernoulli(); progress = false)
        glmm_mm |> report!(st, "glmm_fit"; include_fit = true, warn_singular = false)
        @test report(st, "glmm_fit.n_obs") == "96" && report(st, "glmm_fit.n_groups.g") == "12"
        @test haskey(st, "glmm_fit.aic") && haskey(st, "glmm_fit.bic")
        lrt_rev = MixedModels.likelihoodratiotest(mm1, mm0)
        report!(st, "mm_lrt_rev", lrt_rev; table = true)
        @test startswith(report(st, "mm_lrt_rev"; target = :text), "chi^2(1, N = 96) = ")
        @test occursin("−1", render_table(st, "mm_lrt_rev"; target = :text))

        # Localized style.ci_label propagation into AnovaFun tables & DataFrame report!
        de = APA7(decimal_mark = ",", ci_sep = "; ", ci_label = "-KI", note_label = "Anmerkung.")
        st_de = ReportFun.ReportStore(; style = de)
        df_aov_de = DataFrame(
            id = repeat(1:10, 2),
            cond = vcat(fill("A", 10), fill("B", 10)),
            y = vcat(randn(rng, 10), randn(rng, 10) .+ 1.2),
        )
        aov_de = anova(df_aov_de, :y, :id; within = [:cond])
        em_de = emmeans(aov_de)
        pw_de = AnovaFun.pairwise(em_de)
        @test occursin("95%-KI", render_table(ReportTable(em_de; columns = [:M, :CI], style = de); style = de, target = :text))
        @test occursin("95%-KI", render_table(ReportTable(pw_de; style = de); style = de, target = :text))
        DataFrame(g = ["A"], lo = [1.0], hi = [2.0]) |>
            report!(st_de, "de_ci_tbl"; combine_cols = [(:lo, :hi) => :ci])
        @test occursin("95%-KI", render_table(st_de, "de_ci_tbl"; target = :text))

        # Audit/flattener regression tests: Typst URL & prose quotes, circular includes, prefix unused-entry bug
        mktempdir() do dir
            jp = joinpath(dir, "reg.json")
            sr = ReportFun.ReportStore(jp; source = "reg")
            report!(sr, "foo", 10)
            report!(sr, "foo.bar", 20)
            ReportFun.save!(sr)

            # Prefix unused-entry bug: citing only foo.bar must still flag foo as unused
            t_pref = joinpath(dir, "pref.tex")
            write(t_pref, "Only \\rep{foo.bar}.\n")
            aud_pref = check_manuscript(t_pref; store = sr)
            @test aud_pref.ok && aud_pref.unused_entries == ["foo"]

            # Typst segmenter: https:// URL and 24" prose quote must not swallow #rep or break // comments
            typ_edge = joinpath(dir, "edge.typ")
            write(typ_edge, """
            #import "rep.typ": rep
            See https://example.com and #rep("foo") on a 24" monitor with #rep("foo.bar"). // #rep("ignored.comment")
            An unclosed "quote on line 3
            Next line still expands #rep("foo") // #rep("ignored.line4")
            """)
            aud_edge = check_manuscript(typ_edge; store = sr)
            @test aud_edge.ok && isempty(aud_edge.unused_entries)
            flat_edge = flatten_typst(typ_edge, sr)
            @test occursin("https://example.com and 10 on a 24\" monitor with 20.", flat_edge)
            @test occursin("// #rep(\"ignored.comment\")", flat_edge)
            @test occursin("Next line still expands 10 // #rep(\"ignored.line4\")", flat_edge)

            # Circular \input / #include throws ArgumentError (and duplicate non-circular include is allowed)
            write(joinpath(dir, "cyc_a.tex"), "\\input{cyc_b}\n")
            write(joinpath(dir, "cyc_b.tex"), "\\input{cyc_a}\n")
            @test_throws ArgumentError flatten_latex(joinpath(dir, "cyc_a.tex"), sr; inline_inputs = true)

            write(joinpath(dir, "leaf.tex"), "Val=\\rep{foo}")
            write(joinpath(dir, "dup.tex"), "\\input{leaf}\n\\input{leaf}\n")
            @test count("Val=10", flatten_latex(joinpath(dir, "dup.tex"), sr; inline_inputs = true)) == 2

            write(joinpath(dir, "cyc_a.typ"), "#include \"cyc_b.typ\"\n")
            write(joinpath(dir, "cyc_b.typ"), "#include \"cyc_a.typ\"\n")
            @test_throws ArgumentError flatten_typst(joinpath(dir, "cyc_a.typ"), sr; inline_includes = true)

            write(joinpath(dir, "leaf.typ"), "Val=#rep(\"foo\")")
            write(joinpath(dir, "dup.typ"), "#include \"leaf.typ\"\n#include \"leaf.typ\"\n")
            @test count("Val=10", flatten_typst(joinpath(dir, "dup.typ"), sr; inline_includes = true)) == 2
        end

        # Lossless JSON round-trip of all new entry kinds & table builders
        mktempdir() do dir
            jp = joinpath(dir, "s4.json")
            st2 = ReportFun.ReportStore(jp; source = "s4")
            for (k, e) in st.entries
                ReportFun._put_entry!(st2, k, e)
            end
            for (_, t) in st.tables
                ReportFun._put_table!(st2, t)
            end
            ReportFun.save!(st2)
            loaded = ReportFun.load_store(jp)
            @test report(loaded, "post.hdi"; target = :latex) == report(st, "post.hdi"; target = :latex)
            @test report(loaded, "ht.z1"; target = :text) == report(st, "ht.z1"; target = :text)
            @test report(loaded, "ht.fisher_inf"; target = :text) == report(st, "ht.fisher_inf"; target = :text)
            @test render_table(loaded, "mm_lrt2"; target = :latex) == render_table(st, "mm_lrt2"; target = :latex)
            @test render_table(loaded, "vc_slope"; target = :latex) == render_table(st, "vc_slope"; target = :latex)
            @test render_table(loaded, "ft_multi"; target = :latex) == render_table(st, "ft_multi"; target = :latex)
            @test render_table(loaded, "glm_lrt2"; target = :latex) == render_table(st, "glm_lrt2"; target = :latex)
        end
    end
end
