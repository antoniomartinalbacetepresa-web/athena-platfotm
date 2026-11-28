"""Reject coercion before constructing supposedly sufficient OOS folds."""
from copy import deepcopy
from datetime import datetime, timezone
import random
import pytest
from app.services.recommendation_shadow_walk_forward_plan_service import RecommendationShadowWalkForwardPlanService as Plan

CUTOFF = datetime(2026,1,20,tzinfo=timezone.utc)
CONFIG = dict(minimum_train_rows=1,minimum_validation_rows=1,minimum_test_rows=1,step_rows=1,maximum_folds=3)
ROWS = [{'dataCutoffAt':f'2026-01-{day:02d}T00:00:00+00:00','target':{'excessReturn':day}} for day in range(1,11)]

class Dataset:
    def __init__(self, payload=None):
        self.payload = {'rows':deepcopy(ROWS),'rowCount':len(ROWS)} if payload is None else payload
        self.calls = 0
    def build(self,**kwargs):
        self.calls += 1
        return self.payload
class Split:
    def __init__(self, counts=None):
        self.counts = {'train':4,'validation':4,'test':4,'purged':0} if counts is None else counts
        self.calls = 0
    def build(self,**kwargs):
        self.calls += 1
        return {'counts':self.counts}

def build(dataset=None, split=None, **kwargs):
    return Plan(dataset_service=dataset or Dataset(),split_service=split or Split(),**CONFIG).build(as_of=CUTOFF,horizon_days=kwargs.pop('horizon_days',1),**kwargs)

@pytest.mark.parametrize('field',CONFIG)
@pytest.mark.parametrize('bad',[True,1.9])
def test_configuration_rejects_positive_bool_and_fraction(field,bad):
    with pytest.raises(ValueError): Plan(dataset_service=Dataset(),split_service=Split(),**{**CONFIG,field:bad})

@pytest.mark.parametrize('bad',[True,1.9,'4',0,-1,None])
def test_horizon_invalid_before_dataset(bad):
    dataset=Dataset(); split=Split()
    with pytest.raises(ValueError): build(dataset,split,horizon_days=bad)
    assert dataset.calls == split.calls == 0

@pytest.mark.parametrize('bad',[1,0,'true',None])
def test_benchmark_requires_boolean_before_dataset(bad):
    dataset=Dataset(); split=Split()
    with pytest.raises(ValueError): build(dataset,split,require_benchmark=bad)
    assert dataset.calls == split.calls == 0

@pytest.mark.parametrize('partition',['train','validation','test','purged'])
@pytest.mark.parametrize('bad',[True,4.9,'4',-1,None])
def test_split_counts_cannot_claim_sufficiency_through_coercion(partition,bad):
    split=Split({**Split().counts,partition:bad})
    with pytest.raises(ValueError): build(split=split)
    assert split.calls == 1

@pytest.mark.parametrize('payload',[
    {'rows':ROWS,'rowCount':True},{'rows':ROWS,'rowCount':10.9},
    {'rows':ROWS,'rowCount':'10'},{'rows':ROWS,'rowCount':999},
    {'rows':ROWS,'rowCount':-1},{'rows':None,'rowCount':0},
    {'rows':tuple(ROWS),'rowCount':10},{'rows':[None],'rowCount':1},
    {'rows':[{'dataCutoffAt':'2027-01-01T00:00:00+00:00'}],'rowCount':1}])
def test_dataset_metadata_and_rows_invalid_before_split(payload):
    dataset=Dataset(payload); split=Split()
    with pytest.raises(ValueError): build(dataset,split)
    assert dataset.calls == 1 and split.calls == 0


def test_missing_counts_zero_and_missing_rowcount_uses_actual_length():
    result=build(Dataset({'rows':deepcopy(ROWS)}),Split({}))
    assert result['sourceRowCount'] == len(ROWS)
    assert result['readyFoldCount'] == 0
    assert result['diagnostics'][0]['counts'] == {'train':0,'validation':0,'test':0,'purged':0}

@pytest.mark.parametrize('seed',range(5))
def test_valid_permutations_and_outcome_changes_preserve_fold_boundaries(seed):
    expected=build(require_benchmark=False)
    rows=deepcopy(ROWS); random.Random(seed).shuffle(rows)
    for index,row in enumerate(rows): row['target']={'excessReturn':(-1)**index*999999}
    actual=build(Dataset({'rows':rows,'rowCount':len(rows)}),require_benchmark=False)
    assert actual == expected

@pytest.mark.parametrize('field',CONFIG)
@pytest.mark.parametrize('bad',[False,0,-1,'4',None])
def test_all_other_invalid_configuration_values(field,bad):
    with pytest.raises(ValueError): Plan(dataset_service=Dataset(),split_service=Split(),**{**CONFIG,field:bad})

@pytest.mark.parametrize('counts',[None,[],True,4,'4'])
def test_invalid_counts_container_fails_on_first_split(counts):
    split=Split(); split.counts=counts
    with pytest.raises(ValueError): build(split=split)
    assert split.calls == 1

@pytest.mark.parametrize('payload',[None,[],True,4,'4'])
def test_invalid_dataset_container_fails_before_split(payload):
    dataset=Dataset(); dataset.payload=payload; split=Split()
    with pytest.raises(ValueError): build(dataset,split)
    assert split.calls == 0


def test_valid_large_integers_are_not_arbitrarily_capped():
    dataset=Dataset(); split=Split()
    plan=Plan(dataset_service=dataset,split_service=split,
        **{key:10**30 for key in CONFIG})
    result=plan.build(as_of=CUTOFF,horizon_days=10**30,require_benchmark=True)
    assert result['requirements'] == {'minimumTrainRows':10**30,'minimumValidationRows':10**30,
        'minimumTestRows':10**30,'stepRows':10**30,'maximumFolds':10**30}
    assert result['horizonDays'] == 10**30 and result['readyFoldCount'] == 0
    assert dataset.calls == 1 and split.calls == 0


def test_dense_feature_times_produce_folds_accepted_by_real_evaluator_contract():
    from datetime import timedelta
    from app.services.recommendation_shadow_walk_forward_service import RecommendationShadowWalkForwardService
    start = datetime(2026, 1, 1, tzinfo=timezone.utc)
    rows = [
        {'dataCutoffAt': (start + timedelta(days=day)).isoformat()}
        for day, count in enumerate([1, 1, 1, 10, 1, 1, 1, 10, 1, 1])
        for _ in range(count)
    ]
    plan = Plan(
        dataset_service=Dataset({'rows': rows, 'rowCount': len(rows)}),
        split_service=Split({'train': 20, 'validation': 20, 'test': 20, 'purged': 0}),
        minimum_train_rows=1, minimum_validation_rows=3, minimum_test_rows=3,
        step_rows=1, maximum_folds=10,
    ).build(as_of=CUTOFF, horizon_days=1)
    evaluator = RecommendationShadowWalkForwardService.__new__(RecommendationShadowWalkForwardService)
    normalized = evaluator._validate_folds(plan['folds'])
    assert len(normalized) >= 2
    assert len({fold['as_of'] for fold in normalized}) == len(normalized)
