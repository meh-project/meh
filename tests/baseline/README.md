# Bootstrap baseline

`manifest.txt` is the maintained stage1 compatibility baseline. Each listed
fixture must compile or reject as its own test specifies with the C++ seed.
The complete CTest suite is run with the self-hosted compiler; stage1 remains
feature-frozen except for bootstrap and correctness fixes.

The following self-hosted features are explicit baseline exclusions:

- multi-result match bindings;
- numeric generic properties `T.width` and `T.signed`.

They are covered by the self-hosted language regression suite and are not to
be backported to stage1.
