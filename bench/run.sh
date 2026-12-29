lscpu | grep -E "Model name|^CPU\(s\)|avx512|amx" | cut -c1-160; free -g | head -2
for r in 1 2 3; do
  PYTHONPATH=/tmp/before/pipeline python -W ignore bench/bench.py before
  PYTHONPATH=$PWD/pipeline python -W ignore bench/bench.py after
  PYTHONPATH=$PWD/pipeline python -W ignore bench/bench.py after 4 16
  PYTHONPATH=$PWD/pipeline python -W ignore bench/bench.py after 8 32
done
