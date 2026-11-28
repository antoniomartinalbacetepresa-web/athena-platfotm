"""Synthetic contract regressions for purged temporal calibration partitions."""
from copy import deepcopy
from datetime import datetime, timezone
import pytest
from app.services.recommendation_shadow_temporal_split_service import RecommendationShadowTemporalSplitService

def stamp(month): return datetime(2026, month, 1, tzinfo=timezone.utc)
ARGS = dict(as_of=stamp(10), train_end=stamp(4), validation_end=stamp(7), horizon_days=30)
ROW = dict(snapshotId=1, symbol='SYNTH', horizonDays=30, dataCutoffAt=stamp(1).isoformat(),
           outcomeDueAt=stamp(2).isoformat(), outcomeEvaluatedAt=stamp(3).isoformat())
class Dataset:
    def __init__(self, data=None):
        self.calls = 0
        self.data = data if data is not None else dict(featureSchemaVersion='synthetic', rowCount=1, rows=[deepcopy(ROW)])
    def build(self, **kwargs):
        self.calls += 1
        return self.data
@pytest.mark.parametrize('field,value', [('horizon_days',True),('horizon_days',1.5),('horizon_days','30'),
    ('horizon_days',0),('require_benchmark','false'),('require_benchmark',0)])
def test_invalid_protocol_never_reads_dataset(field,value):
    dataset = Dataset()
    with pytest.raises(ValueError):
        RecommendationShadowTemporalSplitService(dataset_service=dataset).build(**(ARGS|{field:value}))
    assert dataset.calls == 0
@pytest.mark.parametrize('defect',['future-feature','label-before-feature','due-before-feature','label-before-due',
    'boolcount','floatcount','stringcount','wrongcount','rows-object','row-object'])
def test_inconsistent_evidence_cannot_look_like_valid_partitions(defect):
    data = Dataset().data; row = data['rows'][0]
    if defect=='future-feature': row['dataCutoffAt']=datetime(2027,1,1,tzinfo=timezone.utc).isoformat()
    elif defect=='label-before-feature': row['outcomeEvaluatedAt']=datetime(2025,1,1,tzinfo=timezone.utc).isoformat()
    elif defect=='due-before-feature': row['outcomeDueAt']=datetime(2025,1,1,tzinfo=timezone.utc).isoformat()
    elif defect=='label-before-due': row['outcomeDueAt']=stamp(4).isoformat()
    elif defect=='boolcount': data['rowCount']=True
    elif defect=='floatcount': data['rowCount']=1.5
    elif defect=='stringcount': data['rowCount']='1'
    elif defect=='wrongcount': data['rowCount']=2
    elif defect=='rows-object': data['rows']={}
    else: data['rows']=[None]
    with pytest.raises(ValueError):
        RecommendationShadowTemporalSplitService(dataset_service=Dataset(data)).build(**ARGS)
def test_valid_rows_are_accounted_for_and_source_is_immutable():
    data = Dataset().data
    data['rows'] += [dict(ROW,snapshotId=2,dataCutoffAt=stamp(5).isoformat(),outcomeDueAt=stamp(6).isoformat(),outcomeEvaluatedAt=stamp(8).isoformat()),
                     dict(ROW,snapshotId=3,dataCutoffAt=stamp(8).isoformat(),outcomeDueAt=stamp(9).isoformat(),outcomeEvaluatedAt=stamp(9).isoformat())]
    data['rowCount']=3; original=deepcopy(data)
    result=RecommendationShadowTemporalSplitService(dataset_service=Dataset(data)).build(**ARGS)
    assert result['counts']==dict(source=3,train=1,validation=0,test=1,purged=1)
    assert data==original
