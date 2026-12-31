# Single symbol table: one row per statistical symbol, one column per render target.
# Users and extensions can add or override symbols with `register_symbol!`.

const SymbolRow = NamedTuple{(:latex, :typst, :markdown, :html, :text),NTuple{5,String}}

_symrow(latex, typst, markdown, html, text) = SymbolRow((latex, typst, markdown, html, text))
_italic_row(s::String) = _symrow(s, s, "*$(s)*", "<i>$(s)</i>", s)
_italic_word_row(s::String) = _symrow("\\mathit{$(s)}", "italic(\"$(s)\")", "*$(s)*", "<i>$(s)</i>", s)
_upright_row(s::String) = _symrow("\\text{$(s)}", "upright(\"$(s)\")", s, s, s)

const SYMBOLS = Dict{Symbol,SymbolRow}(
    # Italic single-letter statistics
    (Symbol(s) => _italic_row(s) for s in ("M", "N", "n", "b", "t", "z", "F", "U", "W", "H", "r", "d", "p", "P", "B", "Q", "V", "R", "k", "w", "D"))...,
    # Italic multi-letter statistics (APA italicizes SD, SE, Mdn, BF, MSE, SS, df)
    :SD => _italic_word_row("SD"),
    :SE => _italic_word_row("SE"),
    :Mdn => _italic_word_row("Mdn"),
    :MSE => _italic_word_row("MSE"),
    :SS => _italic_word_row("SS"),
    :df => _italic_word_row("df"),
    :df1 => _symrow("\\mathit{df}_{1}", "italic(\"df\")_1", "*df*~1~", "<i>df</i><sub>1</sub>", "df1"),
    :df2 => _symrow("\\mathit{df}_{2}", "italic(\"df\")_2", "*df*~2~", "<i>df</i><sub>2</sub>", "df2"),
    :pd => _italic_word_row("pd"),
    # Upright abbreviations
    :SEM => _upright_row("SEM"),
    :IQR => _upright_row("IQR"),
    :OR => _upright_row("OR"),
    :RR => _upright_row("RR"),
    :HR => _upright_row("HR"),
    :IRR => _upright_row("IRR"),
    :AUC => _upright_row("AUC"),
    :ICC => _upright_row("ICC"),
    :JB => _upright_row("JB"),
    :ROPE => _upright_row("ROPE"),
    :ESS => _upright_row("ESS"),
    # Subscripted / Greek symbols
    :beta => _symrow("\\beta", "beta", "\$\\beta\$", "<i>&beta;</i>", "beta"),
    :phi => _symrow("\\phi", "phi", "\$\\phi\$", "<i>&phi;</i>", "phi"),
    :Fc => _symrow("F_{c}", "F_c", "*F*~c~", "<i>F</i><sub>c</sub>", "Fc"),
    :W_mauchly => _italic_row("W"),
    :W_sw => _italic_row("W"),
    :A2 => _symrow("A^{2}", "A^2", "\$A^{2}\$", "<i>A</i><sup>2</sup>", "A^2"),
    :Rhat => _symrow("\\hat{R}", "hat(R)", "\$\\hat{R}\$", "<i>R&#770;</i>", "Rhat"),
    :dz => _symrow("d_{z}", "d_z", "\$d_{z}\$", "<i>d</i><sub>z</sub>", "dz"),
    :g => _italic_row("g"),
    :etap2 => _symrow("\\eta_{p}^{2}", "eta_p^2", "\$\\eta_{p}^{2}\$", "<i>&eta;</i><sub>p</sub><sup>2</sup>", "eta_p^2"),
    :etag2 => _symrow("\\eta_{G}^{2}", "eta_G^2", "\$\\eta_{G}^{2}\$", "<i>&eta;</i><sub>G</sub><sup>2</sup>", "eta_G^2"),
    :eta2 => _symrow("\\eta^{2}", "eta^2", "\$\\eta^{2}\$", "<i>&eta;</i><sup>2</sup>", "eta^2"),
    :omega2 => _symrow("\\omega^{2}", "omega^2", "\$\\omega^{2}\$", "<i>&omega;</i><sup>2</sup>", "omega^2"),
    :epsilon2 => _symrow("\\varepsilon^{2}", "epsilon^2", "\$\\varepsilon^{2}\$", "<i>&epsilon;</i><sup>2</sup>", "epsilon^2"),
    :eps => _symrow("\\varepsilon", "epsilon", "\$\\varepsilon\$", "<i>&epsilon;</i>", "epsilon"),
    :eps_gg => _symrow("\\varepsilon_{\\text{GG}}", "epsilon_(\"GG\")", "\$\\varepsilon_{\\text{GG}}\$", "<i>&epsilon;</i><sub>GG</sub>", "eps_GG"),
    :eps_hf => _symrow("\\varepsilon_{\\text{HF}}", "epsilon_(\"HF\")", "\$\\varepsilon_{\\text{HF}}\$", "<i>&epsilon;</i><sub>HF</sub>", "eps_HF"),
    :rho => _symrow("\\rho", "rho", "\$\\rho\$", "<i>&rho;</i>", "rho"),
    :tau => _symrow("\\tau", "tau", "\$\\tau\$", "<i>&tau;</i>", "tau"),
    :chisq => _symrow("\\chi^{2}", "chi^2", "\$\\chi^{2}\$", "<i>&chi;</i><sup>2</sup>", "chi^2"),
    :R2 => _symrow("R^{2}", "R^2", "\$R^{2}\$", "<i>R</i><sup>2</sup>", "R^2"),
    :R2_adj => _symrow("R_{\\text{adj}}^{2}", "R_(\"adj\")^2", "\$R_{\\text{adj}}^{2}\$", "<i>R</i><sub>adj</sub><sup>2</sup>", "R_adj^2"),
    :bf01 => _symrow("\\mathit{BF}_{01}", "italic(\"BF\")_(01)", "*BF*~01~", "<i>BF</i><sub>01</sub>", "BF01"),
    :bf10 => _symrow("\\mathit{BF}_{10}", "italic(\"BF\")_(10)", "*BF*~10~", "<i>BF</i><sub>10</sub>", "BF10"),
    :p_min => _symrow("p_{\\min}", "p_(\"min\")", "*p*~min~", "<i>p</i><sub>min</sub>", "p_min"),
    :p_adj => _symrow("p_{\\text{adj}}", "p_(\"adj\")", "*p*~adj~", "<i>p</i><sub>adj</sub>", "p_adj"),
    :p_fwer => _symrow("p_{\\text{FWER}}", "p_(\"FWER\")", "*p*~FWER~", "<i>p</i><sub>FWER</sub>", "p_FWER"),
)

# Quantities bounded in [-1, 1] (leading zero controlled by `leading_zero_bounded`)
const BOUNDED_SYMBOLS = Set{Symbol}([
    :p, :P, :r, :rho, :tau, :phi, :etap2, :etag2, :eta2, :omega2, :epsilon2,
    :eps, :eps_gg, :eps_hf, :W_mauchly, :W_sw, :D, :R2, :R2_adj, :p_min, :p_adj, :p_fwer,
])

# Labelled p-values: `report!(key; p_min = v)` renders threshold-safely like `p` ("< .001")
const P_LABELS = Set{Symbol}([:p_min, :p_adj, :p_fwer])

"""
    register_symbol!(name::Symbol; latex, typst = latex, markdown = "\\\$\$latex\\\$", html = string(name),
                     text = string(name), bounded::Bool = false)

Add or override a statistical symbol used by [`report!`](@ref), [`Sym`](@ref), and custom [`render_kind`](@ref)
methods. `latex` and `typst` are math-mode fragments; `markdown`, `html`, and `text` are inline text.
Set `bounded = true` for quantities in `[-1, 1]` so the style's leading-zero rule applies.

```julia
register_symbol!(:dprime; latex = "d'", typst = "d'", markdown = "*d*′", html = "<i>d</i>′", text = "d'")
```
"""
function register_symbol!(
    name::Symbol;
    latex::AbstractString,
    typst::AbstractString = latex,
    markdown::AbstractString = "\$" * latex * "\$",
    html::AbstractString = string(name),
    text::AbstractString = string(name),
    bounded::Bool = false,
)
    SYMBOLS[name] = _symrow(String(latex), String(typst), String(markdown), String(html), String(text))
    bounded ? push!(BOUNDED_SYMBOLS, name) : delete!(BOUNDED_SYMBOLS, name)
    return SYMBOLS[name]
end

function _symbol_row(name::Symbol)::SymbolRow
    haskey(SYMBOLS, name) && return SYMBOLS[name]
    s = string(name)
    # Unknown symbols: single letters italic, longer names upright
    return length(s) == 1 ? _italic_row(s) : _upright_row(s)
end

symbol_markup(name::Symbol, target::Symbol) = getfield(_symbol_row(name), target)
is_bounded_symbol(name::Symbol) = name in BOUNDED_SYMBOLS

