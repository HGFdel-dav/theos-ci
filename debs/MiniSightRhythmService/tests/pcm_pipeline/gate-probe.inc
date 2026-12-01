// Atomic seam: the exact production GateEnter body is inserted below.
// Deterministic interference is between its load and its compare/exchange.
struct ProbeGate {
 uint64_t value=0;unsigned attempts=0,failures=0;
 uint64_t load(std::memory_order){return value;}
 bool compare_exchange_strong(uint64_t &expected,uint64_t desired,std::memory_order,std::memory_order){
  ++attempts;
  if(failures){--failures;expected=value;return false;}
  if(value!=expected){expected=value;return false;}
  value=desired;return true;
 }
};
struct ProbeSource{ProbeGate gate;};
/* PRODUCTION_GATE */
void gateProbeCases(){
 ProbeSource s{};assert(ProbeGateEnter(&s)&&s.gate.value==1&&s.gate.attempts==1);pass("gate: free source admitted by exactly one CAS");
 s={};s.gate.value=kGateClosed;assert(!ProbeGateEnter(&s)&&s.gate.attempts==0&&s.gate.value==kGateClosed);pass("gate: closed source rejected without CAS");
 s={};s.gate.value=kGateCountMask;assert(!ProbeGateEnter(&s)&&s.gate.attempts==0);pass("gate: count overflow rejected without CAS");
 s={};s.gate.failures=1;assert(!ProbeGateEnter(&s)&&s.gate.attempts==1&&s.gate.value==0);pass("gate: single contention drops instead of retrying");
 s={};s.gate.failures=8;assert(!ProbeGateEnter(&s)&&s.gate.attempts==1&&s.gate.failures==7&&s.gate.value==0);pass("gate: repeated interference cannot create a render retry loop");
}
