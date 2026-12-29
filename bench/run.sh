export PYTHONPATH=$PWD/pipeline
lscpu | grep -E "Model name|^CPU\(s\)"; lscpu | grep -oE "avx512_bf16|amx_bf16|avx512_vnni" | sort -u | tr '\n' ' '; echo
python -W ignore bench/bench.py after
python -W ignore bench/prof.py
