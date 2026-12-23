# The likelihood of 1,000 censored and truncated records through
# CensoredDistributions, before and after the lean windows replace its own.
using CensoredDistributions, EpiAwareADTools, Distributions, ConvolvedDistributions, ForwardDiff, ReverseDiff, Enzyme, Mooncake, DifferentiationInterface, ADTypes, StatsFuns, Random
const DI = DifferentiationInterface; const CD=ConvolvedDistributions; const D = @__DIR__
foreach(f->include(joinpath(D, f)),("node.jl","batch.jl","lean.jl")); const W=Main.Lean
Random.seed!(1); const N=1000; const z1=randn(N); const u=Uniform(0.,1.); const top=rand(15.:30.,N); const ys=[min(floor(rand(LogNormal(1.6+.1z1[i],.5))+rand()),top[i]-1) for i in 1:N]
mk(::Val{:LogNormal},m,s)=LogNormal(m,s); mk(::Val{:Gamma},m,s)=Gamma(1/s^2,exp(m)*s^2)
model(t,L)=(s=zero(t[1]);for i in 1:N; s+=logpdf(double_interval_censored(mk(L,t[1]+t[2]*z1[i],t[3]),u;upper=top[i],interval=1.),ys[i]);end;s)
term(q,μ,σ,m)=(z=(log(q)-μ)/σ; q*normcdf(z)-m*normcdf(z-σ))
hand(μ,σ,m,x)=x<=0 ? zero(m) : (r=term(x,μ,σ,m); x-1<=0 ? r : r-term(x-1,μ,σ,m))
byhand(t,::Val{:LogNormal})=(s=zero(t[1]);for i in 1:N; μ=t[1]+t[2]*z1[i];σ=t[3];m=exp(μ+σ^2/2);s+=log(hand(μ,σ,m,ys[i]+1)-hand(μ,σ,m,ys[i]))-log(hand(μ,σ,m,top[i]));end;s)

src=read(joinpath(D, "timings.jl"), String); i=findfirst("function race",src)[1]; j=findfirst("function show_",src)[1]; include_string(Main,src[i:j-1])
q=[1.6,.1,.5]
B=("ForwardDiff"=>AutoForwardDiff(),"RD replay"=>AutoReverseDiff(compile=true),"Mooncake"=>AutoMooncake(),"Mooncake fwd"=>AutoMooncakeForward(),"Enzyme fwd"=>AutoEnzyme(mode=Enzyme.Forward),"Enzyme rev"=>AutoEnzyme(mode=Enzyme.Reverse))
function run(n,f)
  print(rpad(n,26)," value ",f(q)," µs: ",round(only(race([()->f(q)]))))
  g0=ForwardDiff.gradient(f,q)
  for (b,a) in B; try p=DI.prepare_gradient(f,a,q); g=DI.gradient(f,p,a,q); print("  ",b," ",round(only(race([()->DI.gradient(f,p,a,q)]))), isapprox(g,g0;rtol=1e-5) ? "" : " WRONG $g $g0") catch e; print("  ",b," ERR ",first(sprint(showerror,e),80)) end; end
  println(); flush(stdout)
end
ln=t->model(t,Val(:LogNormal)); ga=t->model(t,Val(:Gamma)); bh=t->byhand(t,Val(:LogNormal))
run("LogNormal today",ln); run("Gamma today",ga); run("LogNormal by hand",bh)
for L in (:Gamma,:LogNormal)
 @eval CD.uniform_window_cdf(c::$L,w::Uniform,x::Real,pe::F) where {F}=W.below(c,w,x)
 @eval CD.uniform_window_ccdf(c::$L,w::Uniform,x::Real,pe::F,upe::G) where {F,G}=W.above(c,w,x)
 @eval CD.partial_expectation(c::$L)=nothing
 @eval CD.upper_partial_expectation(c::$L)=nothing
end
ln2=t->model(t,Val(:LogNormal)); ga2=t->model(t,Val(:Gamma))
run("LogNormal with lean",ln2); run("Gamma with lean",ga2)
