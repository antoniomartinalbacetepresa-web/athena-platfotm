"""Local reactive protection only: deterministic synthetic HTTP, no network/sleeps."""
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timedelta, timezone
from email.utils import format_datetime
import httpx
import pytest
from app.services.twelve_data_history_service import TwelveDataHistoryService, TwelveDataHistoryError, TwelveDataRateLimitError

NOW = datetime(2026, 11, 28, 12, tzinfo=timezone.utc)
ARGS = dict(symbol='SYNTH',mic='XNAS',currency='USD',exchange_timezone='UTC',start=date(2026,1,1),end=date(2026,1,2),limit=2)
SUCCESS = {'status':'ok','meta':{'symbol':'SYNTH','mic_code':'XNAS','currency':'USD','exchange_timezone':'UTC','interval':'1day'},
    'values':[{'datetime':'2026-01-01','open':'10','high':'11','low':'9','close':'10','volume':'1'}]}


def fixture_service(responses, **kwargs):
    state = {'mono':100.,'wall':NOW,'calls':0}
    def handler(request):
        assert 'secret-key' not in str(request.url)
        index = state['calls']; state['calls'] += 1
        status, headers, payload = responses[min(index,len(responses)-1)]
        return httpx.Response(status, headers=headers, json=payload)
    client = httpx.Client(transport=httpx.MockTransport(handler))
    service = TwelveDataHistoryService(client, api_key='secret-key', clock=lambda:state['wall'],
        monotonic_clock=lambda:state['mono'], **kwargs)
    return service, state, client

@pytest.mark.parametrize('status,payload',[(429,{'message':'secret-provider-error'}),(200,{'code':429}),(200,{'code':'429'})])
def test_http_and_json_429_are_typed_sanitized_and_block_http(status,payload):
    service,state,client = fixture_service([(status,{'Retry-After':'10'},payload),(200,{},SUCCESS)])
    with pytest.raises(TwelveDataRateLimitError) as first: service.get_history(**ARGS)
    assert isinstance(first.value,TwelveDataHistoryError) and first.value.retry_after_seconds == 10
    assert str(first.value) == 'Twelve Data rate limit reached'
    state['mono'] += 2.2
    with pytest.raises(TwelveDataRateLimitError) as second: service.get_history(**ARGS)
    assert second.value.retry_after_seconds == 8 and state['calls'] == 1
    state['wall'] -= timedelta(days=1000)
    state['mono'] = 110.
    state['wall'] = NOW
    rows = service.get_history(**ARGS)
    assert state['calls'] == 2 and rows[0]['historicalPointInTimeEligible'] is False
    client.close()

@pytest.mark.parametrize('header,expected',[(None,60),('invalid-secret',60),('-10',60),('1.5',60),('0',1),('1',1),('3601',3600),('9'*5000,3600),('00000000000003',3),
    (format_datetime(NOW+timedelta(seconds=12),usegmt=True),12),
    (format_datetime(NOW-timedelta(days=1),usegmt=True),1),
    (format_datetime(NOW+timedelta(days=1),usegmt=True),3600),('Wed, 01 Jan 2026 12:00:00',60)])
def test_retry_after_policy(header,expected):
    headers = {} if header is None else {'Retry-After':header}
    service,state,client = fixture_service([(429,headers,{'message':'secret'})])
    with pytest.raises(TwelveDataRateLimitError) as error: service.get_history(**ARGS)
    assert error.value.retry_after_seconds == expected
    assert 'secret' not in str(error.value) and 'secret' not in repr(error.value)
    client.close()


def test_wallclock_rollback_cannot_shorten_monotonic_cooldown_and_inputs_still_validate():
    service,state,client = fixture_service([(429,{'Retry-After':'20'},{}),(200,{},SUCCESS)])
    with pytest.raises(TwelveDataRateLimitError): service.get_history(**ARGS)
    state['wall'] -= timedelta(days=100)
    state['mono'] += 5
    with pytest.raises(TwelveDataRateLimitError) as error: service.get_history(**ARGS)
    assert error.value.retry_after_seconds == 15
    for override in ({'symbol':'bad symbol'},{'limit':True},{'start':date(2026,2,1)},{'exchange_timezone':'invalid-zone'}):
        with pytest.raises(TwelveDataHistoryError) as invalid: service.get_history(**{**ARGS,**override})
        assert not isinstance(invalid.value,TwelveDataRateLimitError)
    assert state['calls'] == 1
    client.close()


def test_default_policy_and_no_shared_instance_state():
    first,state1,client1 = fixture_service([(429,{}, {})],default_retry_after_seconds=7)
    second,state2,client2 = fixture_service([(200,{},SUCCESS)])
    with pytest.raises(TwelveDataRateLimitError) as error: first.get_history(**ARGS)
    assert error.value.retry_after_seconds == 7
    assert second.get_history(**ARGS)[0]['close'] == 10.
    assert state1['calls'] == state2['calls'] == 1
    client1.close(); client2.close()


def test_parallel_calls_establish_one_instance_cooldown_without_retries():
    service,state,client = fixture_service([(429,{'Retry-After':'30'}, {})])
    def run(_):
        with pytest.raises(TwelveDataRateLimitError) as error: service.get_history(**ARGS)
        return error.value.retry_after_seconds
    with ThreadPoolExecutor(max_workers=6) as workers:
        assert list(workers.map(run,range(12))) == [30]*12
    assert state['calls'] == 1
    client.close()

@pytest.mark.parametrize('policy',[0,-1,3601,True,1.5])
def test_invalid_default_policy(policy):
    with pytest.raises(ValueError,match='cooldown policy'):
        TwelveDataHistoryService(None,api_key='fixture',default_retry_after_seconds=policy)


def test_invalid_key_during_cooldown_is_rejected_before_http():
    service,state,client = fixture_service([(429,{}, {})])
    with pytest.raises(TwelveDataRateLimitError): service.get_history(**ARGS)
    service._api_key = ''
    with pytest.raises(TwelveDataHistoryError, match='key is missing') as error:
        service.get_history(**ARGS)
    assert not isinstance(error.value,TwelveDataRateLimitError) and state['calls'] == 1
    client.close()


def test_date_header_requires_aware_clock():
    service,state,client = fixture_service([(429,{'Retry-After':format_datetime(NOW,usegmt=True)}, {})])
    state['wall'] = NOW.replace(tzinfo=None)
    with pytest.raises(TwelveDataHistoryError, match='timezone-aware'):
        service.get_history(**ARGS)
    assert state['calls'] == 1
    client.close()


def test_long_provider_delay_is_not_shortened_by_exposed_hint_cap():
    service,state,client = fixture_service([(429,{'Retry-After':'7200'}, {}),(200,{},SUCCESS)])
    with pytest.raises(TwelveDataRateLimitError) as initial:
        service.get_history(**ARGS)
    assert initial.value.retry_after_seconds == 3600
    state['mono'] += 3600
    with pytest.raises(TwelveDataRateLimitError) as still_blocked:
        service.get_history(**ARGS)
    assert still_blocked.value.retry_after_seconds == 3600 and state['calls'] == 1
    state['mono'] += 3600
    assert service.get_history(**ARGS)[0]['historicalPointInTimeEligible'] is False
    assert state['calls'] == 2
    client.close()
