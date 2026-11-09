extern uint64_t preserved_call(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t);
static int preserved_checks(void)
{
	const uint64_t inputs[]={0,1,2,UINT64_MAX,UINT64_C(13176245766935394011),UINT64_C(0x8000000000000000),UINT64_C(0x123456789abcdef)};
	for(unsigned n=0;n<sizeof inputs/sizeof *inputs;n++) for(unsigned mode=0;mode<3;mode++) {
		uint64_t g=mode==2?0:17,h=mode==1?0:19;
		uint64_t a=inputs[n],total=0,tail=3+5+7+11+13+g+h,want=0;
		for(unsigned i=0;i<4;i++) {
			total+=(a+i)*7+3; a^=total;
			if(!total) { want=tail; break; }
			want=h ? total^(a+tail) : total+tail; if(!g)break;
		}
		if(preserved_call(inputs[n],3,5,7,11,13,g,h)!=want) {
			fputs("Callee-saved sentinel or pressure/stack-argument result failed\n",stderr); return 1;
		}
	}
	return 0;
}
