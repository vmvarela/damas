## A separate JS entrypoint avoids Nim's unsupported std/os.paramCount.
## Fixed to the six browser iterations used by the CI workflow.
import ../nim/src/compare

when isMainModule:
  runBench(6)
