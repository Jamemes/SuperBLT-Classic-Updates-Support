#include "profile_detector.hpp"
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <string>
using namespace diesel2;
static unsigned read16(const std::vector<uint8_t>& b,size_t p) {
 if(p>b.size()||b.size()-p<2) throw std::runtime_error("invalid PE");
 return b[p] | unsigned(b[p+1])<<8;
}
static uint32_t read32(const std::vector<uint8_t>& b,size_t p) {
 return read16(b,p) | uint32_t(read16(b,p+2))<<16;
}
static std::vector<ExecSection> executable(const std::vector<uint8_t>& b) {
 if(read16(b,0)!=0x5a4d) throw std::runtime_error("invalid MZ");
 const size_t pe=read32(b,0x3c);
 if(read32(b,pe)!=0x4550||read16(b,pe+4)!=0x14c) throw std::runtime_error("not x86 PE");
 size_t s=pe+24+read16(b,pe+20);
 std::vector<ExecSection> result;
 for(unsigned i=0;i<read16(b,pe+6);++i,s+=40) {
  auto n=read32(b,s+16),o=read32(b,s+20),c=read32(b,s+36);
  if(o>b.size()||n>b.size()-o) throw std::runtime_error("invalid section");
  if(c&0x20000000)result.push_back({b.data()+o,n});
 }
 return result;
}
int main(int argc,char**argv) {
 if(DetectProfile({})!=Profile::Unknown)return 2;
 for(const auto& c:candidates) {
  std::vector<uint8_t> buffer;
  for (auto& sig:c.signatures) {
   for(size_t i=0;i<sig.size;++i)buffer.push_back(sig.bytes[i]);
   buffer.insert(buffer.end(),32,0xcc);
  }
  if(DetectProfile({{buffer.data(),buffer.size()}})!=c.profile)return 3;
  auto duplicate=buffer;
  buffer.insert(buffer.end(),duplicate.begin(),duplicate.end());
  if(DetectProfile({{buffer.data(),buffer.size()}})!=Profile::Unknown)return 4;
 }
 for(int i=1;i<argc;++i) {
  std::ifstream f(argv[i],std::ios::binary);
  std::vector<uint8_t> b{std::istreambuf_iterator<char>(f),{}};
  auto profile=DetectProfile(executable(b));
  const char* name= profile==Profile::Lua51Cdecl?"Lua51Cdecl":profile==Profile::Lua51Fastcall?"Lua51Fastcall":profile==Profile::LuaJitCdecl?"LuaJitCdecl":"Unknown";
  std::cout<<argv[i]<<"\t"<<name<<"\n";
  if(profile==Profile::Unknown)return 5;
 }
}
