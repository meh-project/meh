typedef __INT64_TYPE__ narrow_i64; typedef __UINT64_TYPE__ narrow_u64;
struct WordS8 { narrow_i64 value; };
struct WordS8 CEchoS8(struct WordS8 p) { return p; }
struct WordS16 { narrow_i64 value; };
struct WordS16 CEchoS16(struct WordS16 p) { return p; }
struct WordS32 { narrow_i64 value; };
struct WordS32 CEchoS32(struct WordS32 p) { return p; }
struct WordU8 { narrow_u64 value; };
struct WordU8 CEchoU8(struct WordU8 p) { return p; }
struct WordU16 { narrow_u64 value; };
struct WordU16 CEchoU16(struct WordU16 p) { return p; }
struct WordU32 { narrow_u64 value; };
struct WordU32 CEchoU32(struct WordU32 p) { return p; }
