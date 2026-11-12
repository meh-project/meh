typedef __INT64_TYPE__ address_i64;
typedef __UINT64_TYPE__ address_u64;
struct address_pair { address_i64 x,y; };
struct address_mixed { _Bool first,second; double whole,narrow; };
void CPokeMixed(address_u64 address)
{
	struct address_mixed *p=(struct address_mixed *)address;
	p->first=0;p->second=1;p->whole=-3.5;p->narrow=1.0+0x1p-30;
}
address_i64 CWritePair(address_u64 address)
{
	struct address_pair *p=(struct address_pair *)address;
	p->x=101;return 7;
}
address_i64 CCheckPair(struct address_pair value,address_i64 mark)
{ return value.x+2*value.y+3*mark; }
