# Application testing and benchmarking

Use `test.Cases[T](t, values, name, body)` to run a named case for each value. Nested failures include their case path. Use `test.Property(t, label, count, predicate)` for deterministic integer case seeds and `test.Fuzz(t, label, count, maxBytes, predicate)` for bounded byte inputs. The default seed is 1. A failed predicate prints the case seed for `mehc test --replay SEED`. Use `--seed SEED` to start a different sequence.

Run `mehc test --allocations PATH` to enable the full native runtime. Inside a test, `t.allocations(label, maxCount, maxBytes, body)` checks the number of raw allocation requests and their total requested bytes while the callback runs. Freed allocations count. Scopes follow the logical coroutine across suspension and exclude compiler-generated frame registrations and requests made by other coroutines. Both limits are inclusive.

On Darwin ARM64, `mehc test --coverage NEWFILE PATH` writes a function inventory with source locations and call counts, including functions with zero calls. The report uses the `meh-coverage/v1` schema. A dropped event makes the run fail.

Use `mehc bench --observations NEWFILE PATH` to collect 15 runs, or supply `--count N`. Each JSON line identifies a benchmark, a step and an integer nanosecond duration. A benchmark without steps records total elapsed time. Run `mehc bench compare BEFORE AFTER` to compare matching observations. Disjoint median intervals determine direction. Short, overlapping or missing series yield `inconclusive`. The joint confidence level is at least 95% for independent observations under comparable conditions.
