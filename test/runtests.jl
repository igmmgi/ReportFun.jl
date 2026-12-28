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
            :flatten_latex, :format_p,
        ])
        @static if VERSION >= v"1.11"
            @test Base.ispublic(ReportFun, :ReportStore) && !Base.isexported(ReportFun, :ReportStore)
            @test Base.ispublic(ReportFun, :export_latex) && !Base.isexported(ReportFun, :export_latex)
            @test Base.ispublic(ReportFun, :report_batch) && !Base.isexported(ReportFun, :report_batch)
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
end
