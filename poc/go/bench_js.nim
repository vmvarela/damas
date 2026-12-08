## A separate JS entrypoint avoids Nim's unsupported std/os.paramCount.
## Fixed to the six browser iterations used by the CI workflow.
import ../nim/src/compare

proc nowMs(): float {.importjs: "performance.now()".}

when isMainModule:
  let started = nowMs()
  runBench(6)
  echo "INNER_MS:", nowMs() - started
