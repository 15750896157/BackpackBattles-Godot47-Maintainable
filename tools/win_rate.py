"""Run whole-campaign clear-rate simulations for every enabled character.

Stages an isolated rule-only project (no Game autoloads, source project untouched),
then drives WinRateCLI.gd headless once per worker and merges the summaries.

Usage:
  py -3 tools/win_rate.py --count 60 --output verification/winrate/baseline.json
  py -3 tools/win_rate.py --characters archer,armorer --loadouts "archer=archer_embers"
"""
from pathlib import Path
import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

from developer_tools import stage_project

ROOT = Path(__file__).resolve().parents[1]
ALL_CHARACTERS = ['armorer', 'alchemist', 'archer', 'gunslinger', 'adventurer', 'flame_boxer', 'engineer']


def run_worker(engine: Path, stage: Path, characters, args, output_dir: Path, index: int, seed_base: int, count: int) -> dict:
    report_path = output_dir / f'worker_{index}.json'
    command = [str(engine), '--headless', '--path', str(stage), '--script', 'res://PvE/Rules/tools/WinRateCLI.gd', '--',
               '--characters', ','.join(characters), '--difficulty', args.difficulty,
               '--count', str(count), '--seed-base', str(seed_base)]
    if args.loadouts:
        command += ['--loadouts', args.loadouts]
    if args.verbose:
        command += ['--verbose', '1']
    command += ['--output', str(report_path)]
    completed = subprocess.run(command, capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=args.timeout)
    (output_dir / f'worker_{index}.stdout').write_text(completed.stdout, encoding='utf-8')
    (output_dir / f'worker_{index}.stderr').write_text(completed.stderr, encoding='utf-8')
    if completed.returncode or completed.stderr.strip():
        sys.stderr.write(completed.stdout[-4000:] + '\n' + completed.stderr[-4000:] + '\n')
    summary = {}
    for line in completed.stdout.splitlines():
        if line.startswith('WINRATE_SUMMARY '):
            summary = json.loads(line[len('WINRATE_SUMMARY '):])
    return summary


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--project', type=Path, default=ROOT / 'project')
    parser.add_argument('--engine', type=Path, default=ROOT / 'engine/Godot_v4.7-stable_win64_console.exe')
    parser.add_argument('--characters', default='all')
    parser.add_argument('--difficulty', default='standard')
    parser.add_argument('--count', type=int, default=20, help='runs per character')
    parser.add_argument('--seed-base', type=int, default=900001)
    parser.add_argument('--loadouts', default='', help='overrides like "archer=archer_embers;armorer=armorer_guard"')
    parser.add_argument('--verbose', action='store_true', help='include per-run battle details in the report')
    parser.add_argument('--workers', type=int, default=1, help='parallel engine processes')
    parser.add_argument('--shards', type=int, default=1, help='seed-range chunks per character (workers should cover characters*shards)')
    parser.add_argument('--timeout', type=int, default=7200)
    parser.add_argument('--output', type=Path, default=ROOT / 'verification/winrate/report.json')
    args = parser.parse_args()
    engine, project = args.engine.resolve(), args.project.resolve()
    if not engine.is_file():
        raise ValueError('Godot engine missing: ' + str(engine))
    characters = ALL_CHARACTERS if args.characters.strip() == 'all' else [part.strip() for part in args.characters.split(',') if part.strip()]
    unknown = [name for name in characters if name not in ALL_CHARACTERS]
    if unknown:
        raise ValueError('Unknown characters: ' + ','.join(unknown))
    workers = max(1, min(args.workers, 64))
    shard_count = max(1, args.shards)
    chunk_count = (args.count + shard_count - 1) // shard_count
    output_dir = args.output.resolve().parent
    output_dir.mkdir(parents=True, exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix='BackpackPvEWinRate_')).resolve()
    (stage / '.pve_developer_workspace').write_text('Isolated win-rate simulation workspace. Source project is read-only.\n', encoding='utf-8')
    stage_project(project, stage)
    imported = subprocess.run([str(engine), '--headless', '--path', str(stage), '--editor', '--import', '--quit'],
                              capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=300)
    (output_dir / 'import.stderr').write_text(imported.stderr, encoding='utf-8')
    if imported.returncode or 'SCRIPT ERROR' in imported.stdout + imported.stderr or 'Parse Error' in imported.stdout + imported.stderr:
        sys.stderr.write(imported.stdout[-4000:] + imported.stderr[-4000:]); return 1
    merged = {'ok': True, 'difficulty': args.difficulty, 'count': args.count, 'seed_base': args.seed_base,
              'characters': [], 'errors': [], 'stage': str(stage)}
    if args.loadouts: merged['loadouts'] = args.loadouts
    # Seed-range sharding: every (character, chunk) pair is one engine process so
    # wall time scales with worker count instead of character count.
    tasks = [(name, args.seed_base + chunk * chunk_count, chunk_count)
             for name in characters for chunk in range(shard_count)]
    with ThreadPoolExecutor(max_workers=workers) as pool:
        futures = [pool.submit(run_worker, engine, stage, [name], args, output_dir, index, seed_base, count)
                   for index, (name, seed_base, count) in enumerate(tasks)]
        for future in futures:
            summary = future.result()
            merged['characters'].extend(summary.get('characters', []))
            merged['errors'].extend(summary.get('errors', []))
            if summary.get('run_details'): merged.setdefault('run_details', []).extend(summary['run_details'])
            if not summary.get('ok', False): merged['ok'] = False
            merged['content_version'] = summary.get('content_version', '')
            merged['content_sha256'] = summary.get('content_sha256', '')
            merged['runtime_seconds'] = max(merged.get('runtime_seconds', 0.0), summary.get('runtime_seconds', 0.0))
    merged['characters'].sort(key=lambda row: ALL_CHARACTERS.index(row['character']))
    # Combine per-shard summaries for the same character.
    combined = {}
    for row in merged['characters']:
        slot = combined.setdefault(row['character'], {'character': row['character'], 'runs': 0, 'clears': 0,
            'defeat_breakdown': {}, 'act_sum': 0.0, 'battle_sum': 0.0, 'health_sum': 0.0})
        slot['runs'] += row['runs']
        slot['clears'] += row['clears']
        slot['act_sum'] += row.get('average_act', 0.0) * row['runs']
        slot['battle_sum'] += row.get('average_battles', 0.0) * row['runs']
        slot['health_sum'] += row.get('average_final_health', 0.0) * row['runs']
        for key, value in row.get('defeat_breakdown', {}).items(): slot['defeat_breakdown'][key] = slot['defeat_breakdown'].get(key, 0) + value
    final_rows = []
    for name, slot in combined.items():
        runs = max(1, slot['runs'])
        final_rows.append({'character': name, 'runs': slot['runs'], 'clears': slot['clears'],
            'clear_rate': slot['clears'] / runs, 'average_act': slot['act_sum'] / runs,
            'average_battles': slot['battle_sum'] / runs, 'average_final_health': slot['health_sum'] / runs,
            'defeat_breakdown': slot['defeat_breakdown']})
    merged['characters'] = final_rows
    args.output.resolve().write_text(json.dumps(merged, ensure_ascii=False, indent=2), encoding='utf-8')
    for row in merged['characters']:
        print('%-12s  %3d/%-3d clear  rate=%.1f%%  avg_act=%.2f  avg_battles=%.1f' % (
            row['character'], row['clears'], row['runs'], row['clear_rate'] * 100.0, row['average_act'], row['average_battles']))
    print('report: ' + str(args.output.resolve()))
    return 0 if merged['ok'] else 1


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (ValueError, OSError, subprocess.TimeoutExpired) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
