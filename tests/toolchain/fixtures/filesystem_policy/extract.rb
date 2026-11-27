# Lift actual production bodies. Rename only module identity and dependencies;
# syscall/raw-memory spies supply deterministic failures without native I/O.
stdlib, out, fixture_root = ARGV
require 'digest'
def function(source, name)
 lines = source.lines; first = lines.index { |line| line.match?(/^fn #{Regexp.escape(name)}\(/) }; abort name unless first
 depth = 0; opened = false; result = []
 lines[first..].each do |line|
  result << line; depth += line.count('{') - line.count('}'); opened ||= line.include?('{')
  break if opened && depth == 0
 end
 result.join
end
def rename(body, names)
 body.gsub(/\b(?:#{names.keys.map { |key| Regexp.escape(key) }.join('|')})\b/) { |name| names.fetch(name) }
end
def lifted(body)
 body.gsub(/^fn /, "@unsafe\nfn ")
end
os = %w[os file metadata].map do |name|
  path = "#{stdlib}/os/#{name}.meh"
  File.read(path) if File.file?(path)
end.compact.join("\n")
body = os[/^class File\n\{.*?^\}/m] or abort 'File'
body += %w[Appendfile Writefile writefileMode ReadfileBytes].map { |name| "\n" + function(os, name) }.join
names = {'File'=>'ProbeFile','Appendfile'=>'probeAppendfile','Writefile'=>'probeWritefile','writefileMode'=>'probeWritefileMode','ReadfileBytes'=>'probeReadfileBytes','Read'=>'fileRead','Write'=>'fileWrite','WriteStr'=>'fileWriteStr','Seek'=>'fileSeek','Flush'=>'fileFlush','Close'=>'fileClose','OpenFile'=>'fileOpen','SetLen'=>'fileSetLen'}
names.merge!('FileInfo'=>'ProbeInfo','osDescriptorInfo'=>'fileDescriptorInfo','Base'=>'os.Base')
File.write("#{out}/file.meh", rename(body,names))
source = %w[syscall_os syscall_descriptor_open syscall_descriptor_control syscall_file_io syscall_path_mutation].map { |file| File.read("#{stdlib}/runtime/#{file}.meh") }.join("\n")
parts = %w[syscallStringData syscallPathValid syscallOpenPath syscallOpenPrivatePath syscallOpenFlags syscallOpenFd syscallOpenPrivateFd syscallCreateExclusive syscallChmodPath syscallDescriptorSupported syscallDescriptorChdir syscallRemovePath syscallRemoveDirectoryPath syscallRenamePath syscallMkdirPath syscallSymlinkPath syscallExecutableAccess syscallNativeInt syscallListData syscallListLength syscallRead syscallWrite syscallWriteStr syscallWriteFrom]
names = parts.to_h { |name| [name, 'proof' + name[0].upcase + name[1..]] }
names.merge!('syscall'=>'pathSyscall','syscallError'=>'pathError','rawLoadPtr'=>'pathLoadPtr','rawLoad64'=>'nilProofLoad','syscallDescriptorLock'=>'pathLock','syscallDescriptorUnlock'=>'pathUnlock','syscallClose'=>'pathClose')
File.write("#{out}/paths.meh", lifted(rename(parts.map { |name| function(source,name) }.join("\n"),names)))
source = File.read("#{stdlib}/runtime/syscall_host.meh")
names = {'syscallHostCwd'=>'proofCwd','syscall'=>'cwdSyscall','syscallError'=>'pathError','syscallOpenPrivateFd'=>'proofSyscallOpenPrivateFd','rawAlloc'=>'cwdAlloc','rawFree'=>'cwdFree','syscallClose'=>'cwdClose','syscallHostBufferString'=>'cwdString'}
File.write("#{out}/cwd.meh", rename(function(source,'syscallHostCwd'),names))
parts = %w[syscallHostIsatty syscallHostTerminalSize syscallHostTerminalState syscallHostSetTerminalState]
names = parts.to_h { |name| [name,'proof' + name[0].upcase + name[1..]] }
names.merge!('syscall'=>'terminalSyscall','syscallError'=>'pathError','syscallListData'=>'proofSyscallListData','syscallNativeInt'=>'proofSyscallNativeInt')
File.write("#{out}/terminal.meh", lifted(rename(parts.map { |name| function(source,name) }.join("\n"),names)))
body = os[/^class FileInfo\n\{.*?^\}/m].sub('class FileInfo','class ProbeInfo')
body += %w[osFileInfoNanoseconds osFileInfoTime].map { |name| "\n" + function(File.read("#{stdlib}/os/metadata.meh"),name) }.join
names = {'rawLoad64'=>'metaLoad64','rawLoad32'=>'metaLoad32','rawLoad16'=>'metaLoad16'}
File.write("#{out}/info.meh",rename(body,names))
metadata = "@inc os\n@inc test\n"
directories = "@inc test\nconst SyscallGetdirentries64:uint64 = 253\nconst SyscallGetdents64:uint64 = 254\n"
cases = "fn metadataCases(t:test.Tester)\n{\n"
directory_cases = "fn directoryCases(t:test.Tester)\n{\n"
%w[darwin linux freebsd netbsd openbsd].each do |platform|
 source = File.read("#{stdlib}/os/metadata_#{platform}.meh")
 names = %w[osFileInfo osDescriptorInfo osDecodeFileInfo osStatMetadata osStatIdentity osStatxDevice].to_h { |name| [name,platform + name[0].upcase + name[1..]] }
 names.merge!('FileInfo'=>'ProbeInfo','Base'=>'os.Base','syscall'=>'metaSyscall','rawAlloc'=>'metaAlloc','rawFree'=>'metaFree','rawStore8'=>'metaStore8','syscallNativeInt'=>'proofSyscallNativeInt','syscallError'=>'pathError','syscallStringData'=>'proofSyscallStringData','syscallPathValid'=>'proofSyscallPathValid','rawLoad64'=>'metaLoad64','rawLoad32'=>'metaLoad32','rawLoad16'=>'metaLoad16')
 parts = %w[osFileInfo osDescriptorInfo osDecodeFileInfo osStatMetadata osStatIdentity]; parts << 'osStatxDevice' if platform == 'linux'
 metadata += lifted(rename(parts.map { |name| function(source,name) }.join("\n"),names)) + "\n"
 names = {'osReadDirectory'=>platform+'Directory','syscallOpenPrivateFd'=>'directoryOpen','Close'=>'directoryClose','syscall'=>'directorySyscall','syscallError'=>'pathError','rawAlloc'=>'directoryAlloc','rawFree'=>'directoryFree','rawStore64'=>'directoryStore','rawLoad64'=>'directoryLoad64','rawLoad32'=>'directoryLoad32','rawLoad16'=>'directoryLoad16','rawLoad8'=>'directoryLoad8'}
 directories += lifted(rename(function(source,'osReadDirectory'),names)) + "\n"
 expected = platform == 'openbsd' ? 0 : 40000000123
 cases += <<MEH
metaBytes = metadataRecord("#{platform}"); pathCalls = 0
info, e = #{platform}OsFileInfo("valid", true)
t.expect(e == nil and info.Size == 5 and info.Inode == 17 and info.UID == 1 and info.GID == 2 and info.Modified == 20000000123, "#{platform} independent stat layout")
t.expect(info.Created == #{expected}, "#{platform} reported birthtime")
metaOperation = 0; metaFailure = false; pathCalls = 0
info, e = #{platform}OsDescriptorInfo(73, "opened")
t.expect(e == nil and info.Name == "opened" and info.Size == 5 and info.Inode == 17 and info.Mode == 33188, "#{platform} descriptor uses pathname decoder")
t.expect(metaOperation == #{ {'darwin'=>339,'linux'=>222,'freebsd'=>551,'netbsd'=>440,'openbsd'=>53}.fetch(platform) } and metaDescriptor == 73, "#{platform} descriptor syscall selector and fd")
#{ platform == 'linux' ? 't.expect(metaDescriptorFlags == 0x1000 and metaEmptyPointer != 0 and metaEmptyValue == 0 and (metaMask & 0x800) != 0, "statx descriptor requires a non-null empty C string, AT_EMPTY_PATH and birthtime mask")' : 't.expect(metaDescriptorBuffer == 2000, "descriptor supplies stat output buffer")' }
metaFailure = true
info, e = #{platform}OsDescriptorInfo(73, "opened")
t.expect(info == nil and e != nil and metaLive == 0, "#{platform} descriptor failure frees stat buffer")
metaFailure = false
for badFd = [int64(-100), -1, 2147483648, -2147483649]
{
pathCalls = 0
_, e = #{platform}OsDescriptorInfo(badFd, "invalid")
t.expect(e != nil and pathCalls == 0 and metaLive == 0, "#{platform} descriptor rejects negative and narrowing descriptors before syscall")
}
for bad = ["prefix" + str([byte(0)], 0, 1) + "suffix", nil]
{
pathCalls = 0
_, e = #{platform}OsFileInfo(bad, true); t.expect(e != nil, "#{platform} info validates path")
_, _, _, e = #{platform}OsStatMetadata(bad); t.expect(e != nil, "#{platform} stat validates path")
_, _, errno, e = #{platform}OsStatIdentity(bad); t.expect(errno == 22 and e != nil and pathCalls == 0, "#{platform} identity validates path before syscall")
}
MEH
 if platform == 'linux'
  cases += "t.expect((metaMask & 0x800) != 0, \"statx requests birthtime\")\nclearBirthMask(metaBytes)\ninfo, e = linuxOsFileInfo(\"valid\", true)\nt.expect(e == nil and info.Created == 0, \"statx missing birthtime stays zero\")\n"
 end
 directory_cases += <<MEH
for mode = [int64(0), 1, 2, 3, 4, 5, 6, 7]
{
 directoryReset(); directoryBytes = directoryRecord("#{platform}", "abc", mode)
 if mode == 6 { directoryBytes = directoryBytes[0:1] }
 if mode == 7 { directoryCount = 8193 }
 names, e = #{platform}Directory("valid")
 if mode == 0 { t.expect(e == nil and len(names) == 1 and names[0] == "abc", "#{platform} valid directory record") }
 else if mode == 5 { t.expect(e == nil and len(names) == #{platform == 'linux' ? 1 : 0}, "#{platform} inode zero semantics") }
 else { t.expect(e != nil, "#{platform} malformed directory record " + mode.str()) }
 t.expect(!directoryBad and directoryLive == 0 and directoryCloses == 1, "#{platform} directory bounds and cleanup")
}
MEH
end
cases += "t.expect(metaLive == 0 and !metaBad, \"stat buffers released\")\n}\n@unsafe\nfn clearBirthMask(data:[]byte) { rawStore32(rawLoadPtr(rawAddr(data),24),0,2047) }\n"
directory_cases += "}\n"
File.write("#{out}/metadata.meh",metadata + cases)
File.write("#{out}/directories.meh",directories + directory_cases)
source = File.read("#{stdlib}/runtime/embed.meh")
body = source[/^class RuntimeEmbeddedFile\n\{.*?^\}/m] + "\n" + function(source,'runtimeEmbedRead')
names = {'RuntimeEmbeddedFile'=>'ProbeEmbeddedFile','runtimeEmbedRead'=>'probeEmbedRead','runtimeEmbedFind'=>'probeEmbedFind','embedCRC'=>'probeEmbedCRC'}
File.write("#{out}/embed.meh","@inc gzip\nconst runtimeEmbedMaxSize:int64 = 67108864\n" + rename(body,names))
File.write("#{out}/root.meh", "const fixtureRoot:string = #{fixture_root.dump}\n")
# Check actual target metadata; no production/fixture constants stand in for it.
flags = {'darwin'=>0x1000000,'linux'=>0x80000,'freebsd'=>0x100000,'netbsd'=>0x400000,'openbsd'=>0x10000}
flags.each do |platform, expected|
 %w[arm64 x86_64].each do |arch|
  file = "#{stdlib}/runtime/syscall_#{platform}_#{arch}.meh"; source = File.read(file)
  actual = Integer(source[/^const OpenCloseOnExec:uint64 = (\S+)/,1])
  abort "#{file}: bad O_CLOEXEC" unless actual == expected
  puts "metadata #{platform}/#{arch} CLOEXEC=#{actual} sha256=#{Digest::SHA256.hexdigest(source)}"
 end
end
