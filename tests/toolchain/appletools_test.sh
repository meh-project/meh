#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: appletools_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-appletools.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Apple discovery artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
ruby - "$tmp" <<'RUBY'
require 'fileutils'
root=ARGV.fetch(0)
def plist(values)
 body=values.map { |key,value| "<key>#{key}</key>#{value}" }.join
 %(<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0"><dict>#{body}</dict></plist>)
end
File.write("#{root}/ascii.xml",plist('Identifier'=>'<string>org.example.appletools.binary</string>','Unrelated'=>'<array><integer>1</integer></array>'))
File.write("#{root}/unicode.xml",plist('Identifier'=>'<string>org.example.工具.😀&amp;&lt;</string>'))
values=300.times.to_h { |i| ["key-#{i}",'<array><true/></array>'] }
values['Identifier']='<string>org.example.appletools.binary</string>'
File.write("#{root}/many.xml",plist(values))
FileUtils.mkdir_p("#{root}/bad")
[
 '<plist/>','<plist><dict/><dict/></plist>',
 '<plist><dict><key>Identifier</key></dict></plist>',
 '<plist><dict><key>Identifier</key><integer>42</integer></dict></plist>',
 '<plist><dict><key>Identifier</key><string>x<true/></string></dict></plist>',
 '<plist><dict><key>Identifier</key><string>a</string><key>Identifier</key><string>b</string></dict></plist>',
 '<!DOCTYPE plist [<!ENTITY x SYSTEM "file:///etc/passwd">]><plist><dict><key>Identifier</key><string>&x;</string></dict></plist>'
].each_with_index { |text,i| File.write("#{root}/bad/xml-#{i}",text) }
developer="#{root}/Mock Xcode.app/Contents/Developer"
default="#{developer}/Toolchains/XcodeDefault.xctoolchain"
custom="#{developer}/Toolchains/ArbitraryName.xctoolchain"
xml="#{developer}/Toolchains/AnotherName.xctoolchain"
[default,custom,xml].each do |path|
 FileUtils.mkdir_p("#{path}/usr/bin")
 File.write("#{path}/usr/bin/as","#!/bin/sh\nexit 0\n")
 File.chmod(0755,"#{path}/usr/bin/as")
end
File.write("#{xml}/ToolchainInfo.plist",plist('Identifier'=>'<string>org.example.appletools.xml</string>'))
FileUtils.mkdir_p("#{default}/usr/lib/clang")
sdk="#{developer}/Platforms/MacOSX.platform/Developer/SDKs"
['MacOSX15.0.sdk','OddName.sdk'].each { |name| FileUtils.mkdir_p("#{sdk}/#{name}") }
File.symlink('MacOSX15.0.sdk',"#{sdk}/MacOSX.sdk")
File.write("#{sdk}/OddName.sdk/SDKSettings.json",'{"Version":"15.9","CanonicalName":"macosx15.9.internal"}')
FileUtils.mkdir_p("#{root}/SDK with spaces")
FileUtils.mkdir_p("#{root}/macosx")
clt="#{root}/Command Line Tools"
FileUtils.mkdir_p("#{clt}/usr/lib/clang")
FileUtils.mkdir_p("#{clt}/SDKs/MacOSX15.0.sdk")
File.symlink('MacOSX15.0.sdk',"#{clt}/SDKs/MacOSX.sdk")
RUBY
for name in ascii unicode many; do
 /usr/bin/plutil -convert binary1 -o "$tmp/$name.binary" "$tmp/$name.xml"
done
cp "$tmp/ascii.binary" "$tmp/Mock Xcode.app/Contents/Developer/Toolchains/ArbitraryName.xctoolchain/ToolchainInfo.plist"
ruby - "$tmp" <<'RUBY'
root=ARGV.fetch(0); original=File.binread("#{root}/ascii.binary")
def mutate(root,original,name)
 data=original.dup; yield data; File.binwrite("#{root}/bad/#{name}",data)
end
mutate(root,original,'offset-width') { |b| b.setbyte(b.bytesize-26,0) }
mutate(root,original,'reference-width') { |b| b.setbyte(b.bytesize-25,0) }
mutate(root,original,'count-overflow') { |b| b[b.bytesize-24,8]=[0xffffffffffffffff].pack('Q>') }
mutate(root,original,'root-overflow') { |b| b[b.bytesize-16,8]=[0xffffffffffffffff].pack('Q>') }
mutate(root,original,'table-overflow') { |b| b[b.bytesize-8,8]=[0xffffffffffffffff].pack('Q>') }
mutate(root,original,'truncated') { |b| b.chop! }
trailer=original.bytesize-32; width=original.getbyte(trailer+6); ref=original.getbyte(trailer+7)
number=->(data,at,size) { data.byteslice(at,size).bytes.reduce(0) { |v,b| (v<<8)|b } }
table=number.call(original,trailer+24,8); top=number.call(original,trailer+16,8)
offset=number.call(original,table+top*width,width)
mutate(root,original,'not-dictionary') { |b| b.setbyte(offset,0x51) }
# The independent writer has two root keys, so the references fit inline.
raise 'unexpected fixture root' unless original.getbyte(offset)==0xd2
mutate(root,original,'duplicate-key') { |b| b[offset+1+ref,ref]=b.byteslice(offset+1,ref) }
mutate(root,original,'bad-reference') { |b| b[offset+1,ref]="\xff".b*ref }
unicode=File.binread("#{root}/unicode.binary")
trailer=unicode.bytesize-32; width=unicode.getbyte(trailer+6); ref=unicode.getbyte(trailer+7)
table=number.call(unicode,trailer+24,8); top=number.call(unicode,trailer+16,8)
dict=number.call(unicode,table+top*width,width)
value=number.call(unicode,dict+1+ref,ref); value_at=number.call(unicode,table+value*width,width)
raise 'expected UTF16 fixture' unless unicode.getbyte(value_at)>>4==6
start=value_at+1
if unicode.getbyte(value_at)&15==15
 start+=1+(1<<(unicode.getbyte(start)&15))
end
mutate(root,unicode,'unpaired-surrogate') { |b| b[start,2]=[0xdc00].pack('n') }
RUBY
export MEH_CACHE_DIR="$tmp/cache" CC="$tmp/no-cc" CXX="$tmp/no-cxx"
unset DEVELOPER_DIR TOOLCHAINS SDKROOT
for backend in '' llvm; do
 MEH_BACKEND="$backend" "$compiler" build "$root/tests/toolchain/appletools/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/probe" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
 MEH_LEAK=1 "$tmp/probe" "$tmp" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
 grep -q '^meh leak report: 0 object(s) never freed' "$tmp/run.log"
 cat "$tmp/run.log"
 env -u DEVELOPER_DIR -u TOOLCHAINS -u SDKROOT "$tmp/probe" host > "$tmp/host"
 for command in developer sdk toolchain as strip dsymutil; do
  case "$command" in
   developer) selected=$(/usr/bin/xcode-select -p) ;;
   sdk) selected=$(/usr/bin/xcrun --sdk macosx --show-sdk-path) ;;
   toolchain) selected=$(/usr/bin/xcrun --sdk macosx --show-toolchain-path) ;;
   *) selected=$(/usr/bin/xcrun --find "$command") ;;
  esac
  ruby -e 'puts File.realpath(ARGV.fetch(0))' "$selected"
 done > "$tmp/reference"
 cmp "$tmp/host" "$tmp/reference"
done
printf 'Apple metadata and SDK/tool selection passed with both compiler backends and host-tool controls\n'
