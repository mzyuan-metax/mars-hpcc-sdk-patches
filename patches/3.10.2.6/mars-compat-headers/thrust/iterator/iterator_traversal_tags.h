// Mars HTHPCC port (P17-travtags): hcThrust (/opt/hpcc/include/thrust, vendor
// CCCL 2.8 generation) does not ship thrust/iterator/iterator_traversal_tags.h
// as a top-level header, but the boost-style traversal tags it would define
// already exist in the vendor tree at
//   thrust/iterator/detail/iterator_traversal_tags.h
// (Mars-adapted, #pragma once). cudf 26.12 row_operator/common_utils.cuh
// includes the top-level path for thrust::random_access_traversal_tag (the
// Traversal parameter of thrust::iterator_facade -- hcThrust's iterator_facade
// has the same 6-parameter signature <Derived,Value,System,Traversal,
// Reference,Difference> as CCCL 3.6).
//
// This shim forwards to the vendor detail header instead of redefining the
// tags (redefinition = error; the tags are already visible transitively via
// iterator_facade.h/iterator_adaptor.h). Lives in mars-compat (-I, first in
// search order) so ONLY this path is shadowed; all other <thrust/...> still
// resolve to hcThrust.
#pragma once

#include <thrust/iterator/detail/iterator_traversal_tags.h>