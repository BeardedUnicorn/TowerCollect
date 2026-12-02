// The suites that use the program's own state: the writer's rows, the lanes, what the readers
// remember, the recogniser in use. A run has one of each, so these tests must not run side by
// side. They are gathered under one serialized suite, which holds whether or not the tests are
// run with --no-parallel.

import Testing

@Suite(.serialized) enum SharedStateTests {}
