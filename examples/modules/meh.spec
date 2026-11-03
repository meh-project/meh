// A workspace: the root program (binary 'modules') builds two sub-projects
// into their own directories. libs/maths is a library member reached by the
// root-relative @inc 'libs/maths'; tools/plot is a second binary member that
// pulls in the same library. Build the whole workspace with:
//     meh build examples/modules
root
module example.com/modules
meh 0.23.0
binary modules
project libs/maths
project tools/plot