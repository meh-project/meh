#!/usr/bin/env ruby
# Decode bounded full-runtime captures without running the profiled programme.
require 'json'
require 'open3'
require 'optparse'

options = {limit: 20, events: false, json: false}
parser = OptionParser.new do |o|
 o.banner = 'Usage: memory-trace.rb [--json] [--events] [--limit N] TRACE EXECUTABLE'
 o.on('--site TEXT', 'Filter reported sites/functions and exported events') { |text| options[:site] = text }
 o.on('--json', 'Write a machine-readable summary') { options[:json] = true }
 o.on('--events', 'Include individual records in JSON output') { options[:events] = true; options[:json] = true }
 o.on('--limit N', Integer, 'Number of sites and object lifetimes to report') { |n| options[:limit] = n }
end
begin
 parser.parse!
 raise ArgumentError, parser.to_s unless ARGV.size == 2 && options[:limit].between?(1, 1000)
 trace, executable = ARGV
 symbols_text, errors, status = Open3.capture3('nm', '-n', executable)
 raise "nm failed: #{errors.strip}" unless status.success?
 symbols = symbols_text.lines.map do |line|
  m = line.match(/\A([0-9a-fA-F]+)\s+[tT]\s+(\S+)/)
  m && [m[1].to_i(16), m[2].sub(/\A_/, '')]
 end.compact.sort_by(&:first)
 anchor = symbols.find { |_, name| name == 'mehfn.strRelease' }
 raise 'Executable needs symbols and a static runtime (--static-runtime --static-stdlib --profile-symbols --strip never)' unless anchor
 runtime_names = {}
 Dir.glob(File.expand_path('../stdlib/runtime/*.meh', __dir__)).each do |path|
  File.foreach(path) { |line| m = line.match(/\A(?:extern )?fn\s+(\w+)\(/); runtime_names[m[1]] = true if m }
 end
 names = {1 => 'allocation', 2 => 'free', 3 => 'retain', 4 => 'release', 5 => 'destructor_begin', 6 => 'destructor_end', 7 => 'copy', 8 => 'object_kind', 9 => 'allocator_reuse'}
 counts = Hash.new(0); sites = Hash.new { |h, k| h[k] = {count: 0, bytes: 0} }
 objects = {}; longest = []; records = []; violations = []; copied_bytes = 0; unknown_refs = 0
 summary = nil
 File.open(trace, 'rb') do |file|
  header = file.read(128)
  raise 'Truncated trace header' unless header && header.bytesize == 128
  raise 'Unsupported memory trace format' unless header.byteslice(0, 8) == 'MEHMEM01'
  h = header.unpack('Q<*')
  retained, total, dropped, overflow = h.values_at(2, 3, 4, 5)
  raise 'Invalid trace lengths/counts' unless h[1] == 128 && retained <= 1_000_000 && total >= retained && dropped == total - retained && file.stat.size == 128 + retained * 128
  slide = h[10] - anchor[0]
  symbolise = lambda do |pc|
   return nil if pc == 0
   address = pc - slide - 1
   index = symbols.bsearch_index { |entry| entry[0] > address }
   index = (index || symbols.size) - 1
   return "unknown@0x#{pc.to_s(16)}" if index < 0 || address > symbols.last[0] + 4096
   base, name = symbols[index]
   "#{name}+0x#{(address - base).to_s(16)}"
  end
  retained.times do |sequence|
   v = file.read(128).unpack('Q<*')
   time, id, address, detail, value, coroutine, worker, kind = v.first(8)
   name = names[kind]; raise "Unknown event kind #{kind}" unless name
   frames = v.drop(8).map { |pc| symbolise.call(pc) }.compact
   site = frames.find do |frame|
    function = frame.split('+', 2).first.sub(/\Amehfn\./, '')
    !runtime_names[function] && !function.start_with?('meh_', 'unknown@')
   end || 'runtime/unattributed'
   counts[name] += 1
   row = sites[[name, site]]; row[:count] += 1
   row[:bytes] += detail if kind == 1
   if kind == 7
    copied_bytes += value; row[:bytes] += value
   end
   object_info = objects[id]
   case kind
   when 1
    objects[id] = {id: id, address: address, bytes: detail, capacity: value, allocated_ns: time, site: site, kind: 'raw'} if id != 0
   when 2
    object = objects.delete(id)
    if object
     object[:lifetime_ns] = time - object[:allocated_ns]
     longest << object
     longest.sort_by! { |item| -item[:lifetime_ns] }; longest = longest.first(options[:limit])
    end
   when 5
    object = objects[id]
    object[:destructor] = symbolise.call(detail + 1) if object && detail != 0
   when 3, 4
    unknown_refs += 1 if id == 0
    expected = kind == 3 ? detail + 1 : detail - 1
    violations << {sequence: sequence, id: id, before: detail, after: value} if detail == 0 || value != expected
   when 8
    object = objects[id]
    object[:kind] = {0 => 'string', 1 => 'list_or_byte_storage', 2 => 'map', 3 => 'set', 4 => 'class'}.fetch(detail, 'unknown') if object
   end
   if options[:events] && (!options[:site] || site.include?(options[:site]))
    object_info ||= objects[id]
    record = {sequence: sequence, time_ns: time, event: name, object_id: id, address: address, detail: detail, value: value, coroutine_address: coroutine == 0 ? nil : coroutine, worker_thread: worker, frames: frames}
    record[:runtime_kind] = object_info[:kind] if object_info
    case kind
    when 1 then record.merge!(requested_bytes: detail, capacity_bytes: value)
    when 3, 4 then record.merge!(refcount_before: detail, refcount_after: value)
    when 5, 6 then record.merge!(callback_address: detail, callback: symbolise.call(detail + 1))
    when 7 then record.merge!(source_address: address, destination_address: detail, copied_bytes: value)
    when 8 then record.merge!(category_code: detail, logical_size_bytes: value)
    when 9 then record[:block_capacity_bytes] = detail
    end
    records << record
   end
  end
  summary = {
   schema: 1, complete: dropped == 0 && overflow == 0, retained_events: retained,
   total_events: total, dropped_events: dropped, registry_overflows: overflow,
   live_raw_allocations_at_stop: h[6], live_requested_bytes_at_stop: h[7],
   peak_live_requested_bytes: h[8], allocated_requested_bytes: h[9],
   counts: counts, trace_storage_bytes: h[11] * 32 + h[12] * 128 + 4, copied_bytes: copied_bytes, untracked_reference_events: unknown_refs,
   invalid_reference_transitions: violations,
   site_filter: options[:site],
   top_sites: sites.reject { |key, _| key[1] == 'runtime/unattributed' || (options[:site] && !key[1].include?(options[:site])) }.sort_by { |_, row| -row[:count] }.first(options[:limit]).map { |(event, site), row| {event: event, site: site}.merge(row) },
   longest_completed_lifetimes: longest,
   largest_live_allocations_in_capture: objects.values.sort_by { |item| -item[:bytes] }.first(options[:limit])
  }
 end
 summary[:events] = records if options[:events]
 if options[:json]
  puts JSON.pretty_generate(summary)
 else
  puts "Memory trace: #{summary[:retained_events]}/#{summary[:total_events]} events; #{summary[:complete] ? 'complete' : 'INCOMPLETE'}"
  puts "Dropped: #{summary[:dropped_events]}; registry overflows: #{summary[:registry_overflows]}"
  puts "Requested bytes: allocated #{summary[:allocated_requested_bytes]}, live #{summary[:live_requested_bytes_at_stop]}, peak #{summary[:peak_live_requested_bytes]}"
  puts "Copied bytes: #{copied_bytes}; untracked reference events: #{unknown_refs}"
  puts 'Live-at-stop allocations include runtime state; this is not a leak verdict.'
  counts.each { |event, count| puts "#{event}: #{count}" }
  puts 'Operation count / requested or copied bytes / site:'
  summary[:top_sites].each { |row| puts "#{row[:event]} #{row[:count]} / #{row[:bytes]} / #{row[:site]}" }
  warn "Invalid reference transitions: #{violations.size}" unless violations.empty?
 end
rescue StandardError => e
 warn "memory-trace: #{e.message}"
 exit 1
end
