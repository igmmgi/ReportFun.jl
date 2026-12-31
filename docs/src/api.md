# API

```@docs
ReportFun
```

## Daily reporting

```@docs
report!
report
@report
report_to
report_prefix
format_p
flatten_latex
flatten_typst
flatten_quarto
check_manuscript
render_project
diff_store
ReportFun.ManuscriptAudit
ReportFun.StoreDiff
```

## Tables

```@docs
ReportTable
ReportRef
TableGroupRow
render_table
ReportFun.LatexTableOptions
ReportFun.Sym
ReportFun.RichText
ReportFun.RawTarget
```

## Styles

```@docs
APA7
Nature
AMA
Lancet
IEEE
CustomStyle
ReportFun.AbstractReportStyle
ReportFun.style_config
```

## Store, lifecycle & exporters

```@docs
ReportFun.ReportStore
ReportFun.ReportEntry
ReportFun.save!
ReportFun.load_store
ReportFun.delete_source!
ReportFun.report_flush
ReportFun.report_batch
ReportFun.reset_session!
ReportFun.rendered_path
ReportFun.rendered_flat_map
ReportFun.export_latex
ReportFun.export_quarto
ReportFun.export_typst
```

## Formatting and extension API

```@docs
ReportFun.RenderContext
ReportFun.render_kind
ReportFun.register_symbol!
ReportFun.fmt_num
ReportFun.fmt_int
ReportFun.fmt_df
ReportFun.fmt_p
ReportFun.fmt_stars
ReportFun.fmt_bf
ReportFun.fmt_ci
ReportFun.format_num
ReportFun.format_ci
ReportFun.format_stat
ReportFun.sym_eq
ReportFun.sym_with_df
ReportFun.cell
ReportFun.math_wrap
ReportFun.unit_math
ReportFun.unit_text
ReportFun.en_dash
ReportFun.escape_text
ReportFun.is_math_target
```
