"""Distribute the processed CI build to all existing beta groups.

Apple may still require beta review. A successful submission is reported as
pending, never as installable. Reruns preserve group membership and metadata.
"""
import json
import os
import urllib.error
import urllib.request

from wait_for_testflight import API, BUNDLE_ID, get as apple_get, token


def api_error(error, method, path):
    try:
        errors = json.load(error).get('errors', [])
        codes = ', '.join(str(e.get('code', 'UNKNOWN')) for e in errors)
    except (ValueError, AttributeError):
        codes = 'UNKNOWN'
    return RuntimeError(f'Apple {method} {path}: HTTP {error.code}, codes={codes}. '
                        'Check external beta review, agreements, and key permissions.')


def get(path, query=None):
    try:
        return apple_get(path, query)
    except urllib.error.HTTPError as error:
        raise api_error(error, 'GET', path) from None


def write(method, path, data):
    request = urllib.request.Request(
        API + path, data=json.dumps({"data": data}).encode(), method=method,
        headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=45) as response:
            body = response.read()
            return json.loads(body) if body else None
    except urllib.error.HTTPError as error:
        raise api_error(error, method, path) from None


def relation(resource_type, resource_id):
    return {"data": {"type": resource_type, "id": resource_id}}


def build_groups(build_id):
    # Build beta groups are exposed via include, not a related-resource GET.
    result = get(f'/v1/builds/{build_id}', {'include': 'betaGroups', 'limit[betaGroups]': '50'})
    return {x['id'] for x in result.get('included', []) if x['type'] == 'betaGroups'}


def distribute(version):
    apps = get('/v1/apps', {'filter[bundleId]': BUNDLE_ID})['data']
    if len(apps) != 1:
        raise RuntimeError('Could not uniquely resolve Probably Groceries')
    app_id = apps[0]['id']
    result = get(f'/v1/apps/{app_id}/betaGroups', {'limit': '200'})
    if result.get('links', {}).get('next'):
        raise RuntimeError('Group list is paginated; refusing an incomplete lookup')
    groups = result['data']
    external = {g['id'] for g in groups if not g['attributes']['isInternalGroup']}
    if not external:
        raise RuntimeError('Expected an existing external beta group')
    required = {g['id'] for g in groups}
    builds = get('/v1/builds', {'filter[app]': app_id,
                              'filter[version]': version})['data']
    if len(builds) != 1 or builds[0]['attributes']['processingState'] != 'VALID':
        raise RuntimeError('Expected one valid processed build')
    build_id = builds[0]['id']
    details = get(f'/v1/builds/{build_id}/buildBetaDetail')['data']
    state = details['attributes']['externalBuildState']
    allowed = {'READY_FOR_BETA_SUBMISSION', 'WAITING_FOR_BETA_REVIEW',
               'IN_BETA_REVIEW', 'BETA_APPROVED', 'READY_FOR_BETA_TESTING',
               'IN_BETA_TESTING'}
    if state not in allowed:
        raise RuntimeError(f'External distribution blocked: {state}')

    # Preserve human-written notes. Supply a neutral focus only when absent.
    localizations = get(f'/v1/builds/{build_id}/betaBuildLocalizations')['data']
    notes = os.environ.get('TESTFLIGHT_TEST_NOTES',
                           'המלצות בזהב בתוך הרשימה באייפון ובשעון. אפשר לסמן שנקנה, להחליק להסרה או ללחוץ לחיצה ארוכה באייפון להסבר.')
    hebrew = next((x for x in localizations if x['attributes']['locale'] == 'he'), None)
    if hebrew is None:
        write('POST', '/v1/betaBuildLocalizations', {
            'type': 'betaBuildLocalizations',
            'attributes': {'locale': 'he', 'whatsNew': notes},
            'relationships': {'build': relation('builds', build_id)}})
    elif not (hebrew['attributes'].get('whatsNew') or '').strip():
        write('PATCH', f"/v1/betaBuildLocalizations/{hebrew['id']}", {
            'type': 'betaBuildLocalizations', 'id': hebrew['id'],
            'attributes': {'whatsNew': notes}})
    write('PATCH', f"/v1/buildBetaDetails/{details['id']}", {
        'type': 'buildBetaDetails', 'id': details['id'],
        'attributes': {'autoNotifyEnabled': True}})
    if state == 'READY_FOR_BETA_SUBMISSION':
        write('POST', '/v1/betaAppReviewSubmissions', {
            'type': 'betaAppReviewSubmissions',
            'relationships': {'build': relation('builds', build_id)}})

    for group_id in sorted(required - build_groups(build_id)):
        # Additive relationship: older builds/testers remain untouched.
        write('POST', f'/v1/betaGroups/{group_id}/relationships/builds',
              [{'type': 'builds', 'id': build_id}])
    state = get(f'/v1/builds/{build_id}/buildBetaDetail')['data']['attributes']['externalBuildState']
    if state in {'BETA_APPROVED', 'READY_FOR_BETA_TESTING'}:
        write('POST', '/v1/buildBetaNotifications', {
            'type': 'buildBetaNotifications',
            'relationships': {'build': relation('builds', build_id)}})

    # Verify the association from the build, including on reruns.
    if required - build_groups(build_id):
        raise RuntimeError('Not all beta group associations were confirmed')
    print(f'Confirmed {len(groups)} groups ({len(external)} external).')
    attributes = get(f'/v1/builds/{build_id}/buildBetaDetail')['data']['attributes']
    if not attributes['autoNotifyEnabled']:
        raise RuntimeError('Automatic external tester notification was not confirmed')
    state = attributes['externalBuildState']
    if state not in allowed - {'READY_FOR_BETA_SUBMISSION'}:
        raise RuntimeError(f'External submission was not confirmed: {state}')
    status = ('available to all beta groups' if state == 'IN_BETA_TESTING'
              else f'assigned to all groups; Apple external state={state}; automatic notification enabled')
    summary = f'Build {version}: {status}.\n'
    print(summary, flush=True)
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as file:
            file.write(summary)


if __name__ == '__main__':
    try:
        version = os.environ.get('TESTFLIGHT_BUILD_NUMBER') or os.environ['GITHUB_RUN_NUMBER']
        if not version.isdecimal():
            raise SystemExit('TestFlight build number must contain only digits')
        distribute(version)
    except urllib.error.HTTPError as error:
        # Never log raw responses, account data, headers, or signing tokens.
        raise SystemExit(f'External TestFlight distribution failed: HTTP {error.code}. '
                         'Check beta review, agreements, and API key permissions in App Store Connect.') from None
