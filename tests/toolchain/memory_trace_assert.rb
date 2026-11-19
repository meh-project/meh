require 'json'
work = ARGV.fetch(0)
normal, truncated, overflow = %w[normal truncated overflow].map { |name| JSON.parse(File.read(File.join(work, name + '.json'))) }
raise 'Complete trace marked incomplete' unless normal.fetch('complete')
raise 'Bad ARC transition' unless normal.fetch('invalid_reference_transitions').empty?
counts = normal.fetch('counts')
%w[allocation free retain release copy allocator_reuse object_kind destructor_begin destructor_end].each do |name|
 raise "Missing #{name}" unless counts.fetch(name, 0) > 0
end
raise 'Destructor pair mismatch' unless counts.fetch('destructor_begin') == counts.fetch('destructor_end')
events = normal.fetch('events')
allocations = events.select { |event| event['event'] == 'allocation' }
raise 'Reused object identity' unless allocations.map { |event| event.fetch('object_id') }.uniq.size == allocations.size
raise 'Address reuse not exercised' unless allocations.group_by { |event| event.fetch('address') }.any? { |_, entries| entries.size > 1 }
raise 'Missing coroutine context' unless events.map { |event| event['coroutine_address'] }.compact.uniq.size >= 5
raise 'Missing thread context' unless events.all? { |event| event.fetch('worker_thread') > 0 }
raise 'Non-monotonic records' unless events.map { |event| event.fetch('time_ns') }.each_cons(2).all? { |a, b| a <= b }
raise 'Missing user call-site attribution' unless events.any? { |event| event.fetch('frames').any? { |frame| frame.include?('traceWorker+') } }
if ENV.fetch('MEH_BACKEND', '') != 'llvm'
 scalar_store = events.select { |event| event.fetch('frames').any? { |frame| frame.include?('traceScalarStore+') } }
 raise 'Scalar store was not traced' if scalar_store.empty?
 raise 'Scalar store retained its list during pure conversion' if scalar_store.any? { |event| event['event'] == 'retain' }
end
raise 'Missing copy accounting' unless normal.fetch('copied_bytes') >= 12
reference = events.find { |event| event['event'] == 'retain' }
raise 'Missing named reference fields' unless reference.fetch('refcount_before') == reference.fetch('detail') && reference.fetch('refcount_after') == reference.fetch('value')
copy = events.find { |event| event['event'] == 'copy' }
raise 'Missing named copy fields' unless copy.fetch('source_address') == copy.fetch('address') && copy.fetch('destination_address') == copy.fetch('detail') && copy.fetch('copied_bytes') == copy.fetch('value')
raise 'Invalid live/peak accounting' unless normal.fetch('peak_live_requested_bytes') >= normal.fetch('live_requested_bytes_at_stop')
raise 'Missing lifetime tracking' unless normal.fetch('longest_completed_lifetimes').any? { |object| object.fetch('lifetime_ns') > 0 }
raise 'Truncation not reported' unless !truncated.fetch('complete') && truncated.fetch('retained_events') == 8 && truncated.fetch('dropped_events') > 0
raise 'Registry overflow not reported' unless !overflow.fetch('complete') && overflow.fetch('registry_overflows') > 0
raise 'Untracked allocations need ID zero' unless overflow.fetch('events').any? { |event| event['event'] == 'allocation' && event['object_id'] == 0 }
raise 'Untracked allocation claimed as live' if overflow.fetch('largest_live_allocations_in_capture').any? { |object| object.fetch('id') == 0 }
