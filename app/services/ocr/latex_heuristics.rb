module Ocr
  # Best-effort, conservative conversion of simple plain-text maths/chemistry into LaTeX-ish notation.
  # Only unambiguous patterns are touched; everything else is returned unchanged.
  class LatexHeuristics < BaseService
    ELEMENTS = %w[
      H He Li Be B C N O F Ne Na Mg Al Si P S Cl Ar K Ca Sc Ti V Cr Mn Fe Co Ni Cu Zn Ga Ge As Se Br Kr Rb Sr Y Zr Nb Mo
      Tc Ru Rh Pd Ag Cd In Sn Sb Te I Xe Cs Ba La Ce Pr Nd Pm Sm Eu Gd Tb Dy Ho Er Tm Yb Lu Hf Ta W Re Os Ir Pt Au Hg Tl
      Pb Bi Po At Rn Fr Ra Ac Th Pa U Np Pu
    ].freeze
    DIATOMIC = %w[H N O F Cl Br I].freeze
    COMMON_NO_DIGIT = %w[NaCl HCl NaOH KOH KCl NaF HF HBr HI KBr KI AgCl CaO MgO].freeze
    FORMULA = /(?<![[:alnum:]\\{])(?:[A-Z][a-z]?\d*)+(?![[:alnum:]}])/

    def initialize(text)
      super()
      @text = text.to_s
    end

    def call
      result = @text.dup
      result = powers(result)
      result = roots(result)
      result = fractions(result)
      chemistry(result)
    end

    private

    # x^2 -> x^{2}, 10^-3 -> 10^{-3}, x^n -> x^{n}. Already braced exponents are left alone.
    def powers(text)
      text.gsub(/([[:alnum:])\]])\^(-?\d+|[A-Za-z])(?![[:alnum:]{])/) { "#{Regexp.last_match(1)}^{#{Regexp.last_match(2)}}" }
    end

    # sqrt(x+1) -> \sqrt{x+1}; √9 -> \sqrt{9}; √x -> \sqrt{x}
    def roots(text)
      text = text.gsub(/(?<![\\[:alpha:]])sqrt\(([^()]+)\)/) { "\\sqrt{#{Regexp.last_match(1)}}" }
      text = text.gsub(/√\(([^()]+)\)/) { "\\sqrt{#{Regexp.last_match(1)}}" }
      text.gsub(/√(\d+(?:\.\d+)?|[A-Za-z])/) { "\\sqrt{#{Regexp.last_match(1)}}" }
    end

    # 3/4 -> \frac{3}{4} only between plain digits, never inside dates or longer chains (12/05/2023).
    def fractions(text)
      text.gsub(%r{(?<![\d/.\\])(\d{1,4})/(\d{1,4})(?![\d/])}) { "\\frac{#{Regexp.last_match(1)}}{#{Regexp.last_match(2)}}" }
    end

    def chemistry(text)
      text.gsub(FORMULA) { |token| chemical?(token) ? "\\ce{#{token}}" : token }
    end

    def chemical?(token)
      return true if COMMON_NO_DIGIT.include?(token)
      return false unless token.match?(/\d/)

      parts = token.scan(/([A-Z][a-z]?)(\d*)/)
      return false unless parts.all? { |symbol, _| ELEMENTS.include?(symbol) }
      return DIATOMIC.include?(parts.first.first) && parts.first.last.to_i == 2 if parts.size == 1

      true
    end
  end
end
