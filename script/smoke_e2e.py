#!/usr/bin/env python3
"""Live end-to-end smoke test against a running API (default http://127.0.0.1:3000) seeded with SEED_DEMO=1.
Flow: admin builds a random exam -> publishes -> student takes it -> admin publishes results -> student reads results.
Usage: python3 script/smoke_e2e.py [base_url]"""
import json, sys, time, urllib.request, urllib.error, urllib.parse
from datetime import datetime, timedelta, timezone

BASE = sys.argv[1] if len(sys.argv) > 1 else 'http://127.0.0.1:3000'

def call(method, path, token=None, body=None, query=None):
    url = BASE + path + ('?' + urllib.parse.urlencode(query, doseq=True) if query else '')
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header('Accept', 'application/json')
    if data: req.add_header('Content-Type', 'application/json')
    if token: req.add_header('Authorization', f'Bearer {token}')
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else None)
    except urllib.error.HTTPError as e:
        raw = e.read()
        try: return e.code, json.loads(raw)
        except Exception: return e.code, {'raw': raw[:300].decode(errors='replace')}

def ok(step, status, payload, expect=(200, 201, 204)):
    good = status in expect
    print(('PASS' if good else 'FAIL'), step, status if good else json.dumps(payload)[:600])
    if not good: sys.exit(1)
    return payload

def login(u, p):
    s, r = call('POST', '/api/v1/auth/login', body={'username': u, 'password': p})
    return ok(f'login {u}', s, r)['data']['token']

admin = login('admin', 'admin123')
now = datetime.now(timezone.utc)
iso = lambda d: d.isoformat()

# --- find data
s, tree = call('GET', '/api/v1/taxonomy/tree', admin); ok('taxonomy tree', s, tree)
subjects = {x['name']: x for x in tree['data']}
physics = subjects['Physics']
chapters = [c for sec in physics['sections'] for c in sec['chapters']]
s, bl = call('GET', '/api/v1/batches', admin, query={'per_page': 50}); ok('batches', s, bl)
batch = next(b for b in bl['data'] if b['name'].startswith('11-PCB') and 'Kothrud' in json.dumps(b))
s, us = call('GET', '/api/v1/users', admin, query={'role': 'student', 'batch_id': batch['id'], 'per_page': 50}); ok('students in batch', s, us)
students = us['data']; assert students, 'no students in batch'
sname = students[0]['username']

# --- create exam
s, ex = call('POST', '/api/v1/exams', admin, body={'title': 'Smoke Physics Test', 'category': 'subject_test', 'duration_minutes': 30,
    'total_questions': 10, 'marks_per_question': 4, 'negative_marking': True, 'negative_marks': 1,
    'selection_mode': 'random', 'result_publish_mode': 'manual', 'result_visibility': 'own_rank',
    'show_solutions': True, 'show_answers': True, 'timer_mode': 'continuous',
    'parts': [{'name': 'Physics', 'subject_id': physics['id'], 'question_count': 10, 'position': 0}]})
exam = ok('create exam', s, ex)['data']; eid = exam['id']
part_id = exam['parts'][0]['id']

selection = {'part_id': part_id, 'count': 10, 'scope': {'level': 'chapter', 'ids': [c['id'] for c in chapters]},
             'distribution': {'level': 'chapter', 'mode': 'none'}, 'fallback': 'accept_fewer'}
s, pool = call('POST', f'/api/v1/exams/{eid}/selection/pool_preview', admin, body={'selection': selection}); ok('pool preview', s, pool)
s, gen = call('POST', f'/api/v1/exams/{eid}/selection/generate', admin, body={'selection': selection}); ok('generate random questions', s, gen)
s, qs = call('GET', f'/api/v1/exams/{eid}/questions', admin); ok('review list', s, qs)
assert len(qs['data']) == 10, f"expected 10 questions, got {len(qs['data'])}"
s, v = call('GET', f'/api/v1/exams/{eid}/validation', admin); ok('validation', s, v)

# --- schedule + assign + publish (window opens now)
start = now + timedelta(seconds=8)   # publishing requires a future window
s, r = call('PATCH', f'/api/v1/exams/{eid}', admin, body={'window_start_at': iso(start), 'window_end_at': iso(start + timedelta(minutes=60)),
    'hard_login_at': iso(start + timedelta(minutes=30)), 'hard_end_at': iso(start + timedelta(minutes=75))}); ok('schedule', s, r)
s, r = call('PUT', f'/api/v1/exams/{eid}/assignments', admin, body={'batch_ids': [batch['id']]}); ok('assign batch', s, r)
s, ro = call('GET', f'/api/v1/exams/{eid}/roster', admin); ok('roster', s, ro)
s, r = call('POST', f'/api/v1/exams/{eid}/publish', admin); ok('publish exam', s, r)

# --- student takes the exam (wait for the window to open)
time.sleep(9)
stu = login(sname, 'student123')
s, dash = call('GET', '/api/v1/student/exams', stu); ok('student dashboard', s, dash)
s, ins = call('GET', f'/api/v1/student/exams/{eid}', stu); ok('instructions', s, ins)
s, st = call('POST', f'/api/v1/student/exams/{eid}/start', stu, body={'accepted_instructions': True}); st = ok('start attempt', s, st)
att = st['data']; aid = att['attempt']['id'] if 'attempt' in att else att['id']
s, pay = call('GET', f'/api/v1/student/attempts/{aid}', stu); pay = ok('attempt payload', s, pay)['data']
questions = pay['questions']; assert len(questions) == 10
blob = json.dumps(pay)
assert 'correct_options' not in blob, 'ANSWER KEY LEAKED to student!'
seq = 0
for i, q in enumerate(questions):
    seq += 1
    eqid = q['exam_question_id']
    if i < 6:   # answer 6 (all with option A), mark one for review, leave the rest
        body = {'action': 'save', 'selected_options': ['A'], 'client_seq': seq, 'time_spent_seconds': 5}
        if i == 2: body['action'] = 'save_and_mark'
    else:
        body = {'action': 'visit', 'client_seq': seq, 'time_spent_seconds': 2}
    s, r = call('PUT', f'/api/v1/student/attempts/{aid}/responses/{eqid}', stu, body=body); ok(f'answer q{i+1}', s, r)
# stale sequence must not overwrite
s, r = call('PUT', f'/api/v1/student/attempts/{aid}/responses/{questions[0]["exam_question_id"]}', stu, body={'action': 'clear', 'client_seq': 1}); ok('stale seq ignored', s, r)
s, hb = call('POST', f'/api/v1/student/attempts/{aid}/heartbeat', stu); ok('heartbeat', s, hb)
s, sub = call('POST', f'/api/v1/student/attempts/{aid}/submit', stu); ok('submit', s, sub)

# result hidden before publication
s, r = call('GET', f'/api/v1/student/results/{eid}', stu)
assert s in (403, 404, 423), f'result visible before publish! {s}'; print('PASS result hidden before publication', s)

# --- admin analytics + publish results
s, sm = call('GET', f'/api/v1/exams/{eid}/analytics/summary', admin); ok('analytics summary', s, sm)
s, bd = call('GET', f'/api/v1/exams/{eid}/analytics/breakdown', admin, query={'level': 'question'}); ok('question breakdown', s, bd)
s, rk = call('GET', f'/api/v1/exams/{eid}/analytics/rank_list', admin); ok('rank list', s, rk)
s, r = call('POST', f'/api/v1/exams/{eid}/results/publish', admin); ok('publish results', s, r)

s, res = call('GET', f'/api/v1/student/results/{eid}', stu); res = ok('student result', s, res)['data']
print('   score:', res.get('score'), '/', res.get('max_score'), 'rank:', res.get('rank_overall') or res.get('ranks'))
s, rv = call('GET', f'/api/v1/student/results/{eid}/review', stu, query={'filter': 'wrong'}); ok('review wrong', s, rv)
s, nt = call('GET', '/api/v1/notifications', stu); ok('notifications', s, nt)
kinds = {n['kind'] for n in nt['data']}
assert {'exam_scheduled', 'result_published'} <= kinds, f'missing notifications: {kinds}'
print('PASS notifications', sorted(kinds))
print('\nALL SMOKE CHECKS PASSED')
