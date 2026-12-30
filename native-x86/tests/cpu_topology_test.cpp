#include "cpu_topology_fix.hpp"
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <string>
using namespace diesel2;
static std::vector<uint8_t> fixture(const CpuDivPattern& p) {
 std::vector<uint8_t> b(1024,0xcc); size_t i=768;
 std::memcpy(b.data()+i,p.block,p.size);
 auto d=b.data()+i+p.jump+1;
 uint32_t rel=uint32_t(d[0]) | uint32_t(d[1])<<8 | uint32_t(d[2])<<16 | uint32_t(d[3])<<24;
 int64_t off=(rel&0x80000000u)?int64_t(rel)-0x100000000ll:int64_t(rel);
 auto dest=int64_t(i+p.jump+5)+off;
 if(dest<0 || uint64_t(dest)+p.targetSize>b.size()) throw std::runtime_error("bad test fixture");
 std::memcpy(b.data()+dest,p.target,p.targetSize);
 return b;
}
static uint16_t u16(const std::vector<uint8_t>& b,size_t p) {
 if(p>b.size() || b.size()-p<2)throw std::runtime_error("invalid PE");
 return uint16_t(b[p] | uint16_t(b[p+1])<<8);
}
static uint32_t u32(const std::vector<uint8_t>& b,size_t p) {
 return u16(b,p)|uint32_t(u16(b,p+2))<<16;
}
int main(int argc,char**argv){
 // All possible six-bit fields decode to 1..64; 63 previously sign-extended to -1.
 for(uint32_t i=0;i<64;++i) if(DecodeAddressableCoreIds((i<<26)|0x004121)!=i+1)return 1;
 for(const auto&p:cpuDivPatterns) {
  auto b=fixture(p); auto view=[&](){return ExecSection{b.data(),b.size()};};
  auto r=FindCpuDivPatch({view()});
  if(r.status!=CpuDivStatus::NeedsFix||r.address!=b.data()+768+p.opcode)return 2;
  b[768+p.opcode]=r.replacement;
  if(FindCpuDivPatch({view()}).status!=CpuDivStatus::AlreadyFixed)return 3;
  b[768+p.opcode]=r.expected;
  if(FindCpuDivPatch({view(),view()}).status!=CpuDivStatus::Ambiguous)return 4;
  b[768+p.jump+1]^=1;
  if(FindCpuDivPatch({view()}).status!=CpuDivStatus::NotFound)return 5;
 }
 for(int i=1;i<argc;++i) {
  std::ifstream f(argv[i],std::ios::binary);std::vector<uint8_t>b{std::istreambuf_iterator<char>(f),{}};
  if(u16(b,0)!=0x5a4d)throw std::runtime_error("invalid MZ");
  size_t pe=u32(b,0x3c);if(u32(b,pe)!=0x4550 || u16(b,pe+4)!=0x14c)throw std::runtime_error("not x86 PE");
  size_t sec=pe+24+u16(b,pe+20);std::vector<ExecSection> s;
  for(unsigned j=0;j<u16(b,pe+6);++j,sec+=40) {
   size_t span=u32(b,sec+16),off=u32(b,sec+20);
   if(off>b.size()||span>b.size()-off)throw std::runtime_error("invalid section");
   if(u32(b,sec+36)&0x20000000u)s.push_back({b.data()+off,span});
  }
  auto r=FindCpuDivPatch(s);
  std::cout<<argv[i]<<"\t"<<(r.status==CpuDivStatus::NeedsFix?"needs_fix":r.status==CpuDivStatus::AlreadyFixed?"already_fixed":r.status==CpuDivStatus::Ambiguous?"ambiguous":"not_found");
  if(r.address)std::cout<<"\t"<<(r.address-b.data())<<"\t"<<std::hex<<unsigned(r.expected)<<"->"<<unsigned(r.replacement)<<std::dec;
  std::cout<<"\n";
  if(r.status==CpuDivStatus::Ambiguous)return 6;
  if(r.status==CpuDivStatus::NeedsFix) {
   const size_t offset=r.address-b.data();
   if(b[offset]!=r.expected)return 7;
   b[offset]=r.replacement;
   if(FindCpuDivPatch(s).status!=CpuDivStatus::AlreadyFixed)return 8;
   b[offset]=r.expected;
  }
 }
}
