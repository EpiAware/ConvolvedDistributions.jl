module ConvolvedDistributionsChainRulesCoreExt

using ConvolvedDistributions: ConvolvedDistributions as CD, _NO_DERIVATIVE
using ChainRulesCore: ChainRulesCore

for f in _NO_DERIVATIVE
    @eval ChainRulesCore.@non_differentiable CD.$(nameof(f))(::Any...)
end

end
