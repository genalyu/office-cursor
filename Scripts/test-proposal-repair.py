"""Bounded model-format repair, with real validation and no model/PowerPoint access."""
import importlib.util
import copy
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('staging', Path(__file__).with_name('stage-drawing.py'))
staging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(staging)


class ProposalRepairTests(unittest.TestCase):
    def test_invalid_compact_and_xml_outputs_recover_without_changing_intent(self):
        source = Path(__file__).resolve().parents[1]/'Examples/Tab-Demo.pptx'
        original = source.read_bytes()
        state = dict(document=str(source),slideID=256,width=720,height=540,objects=[
            dict(id=json.dumps([f'TextBox {i}',1]),text=text,x=60+(i-1)*190,y=200,
                 width=145,height=45,rotation=0,fontSize=22)
            for i,text in enumerate(('Research','Design','Deliver'),1)])
        invalids = [
            dict(summary='bad',drawing='',replaceID=None,shapeInsert={'untrusted':'FORWARD_PRIVATE_DATA'}),
            dict(summary='bad',drawing='<p:sp',replaceID=2),
            dict(summary='bad',drawing='<p:sp/>',replaceID=2),
            None]
        valid = dict(summary='Update label',drawing='',replaceID=2,textEdit=dict(text='Discover',fontSize=None))
        for invalid in invalids:
            with self.subTest(invalid=invalid), tempfile.TemporaryDirectory() as folder:
                root=Path(folder);history=root/'history.json';history.write_text(json.dumps([state]))
                initial_history=history.read_bytes()
                def render(source,slide,fragment,output,replace_id,**kwargs):
                    output.mkdir()
                    staging.stage(source,slide,fragment,output/'after.pptx',replace_id)
                    return True
                with patch.object(staging,'api_proposal',side_effect=copy.deepcopy([invalid,valid])) as model, \
                     patch.object(staging,'render_pair',side_effect=render) as renderer, \
                     patch.object(staging.time,'sleep') as sleep:
                    staging.predict_preview(source,'256',history,root/'out',api={'model':'test'},
                                            user_instruction='Change only the first label to Discover.')
                self.assertEqual(model.call_count,2)
                self.assertEqual(renderer.call_count,1)
                sleep.assert_not_called()
                first,second=model.call_args_list
                self.assertEqual(first.args[2],second.args[2])
                self.assertIn('previous response failed local validation',second.args[1])
                self.assertNotIn('FORWARD_PRIVATE_DATA',second.args[1]+second.args[2])
                self.assertEqual(history.read_bytes(),initial_history)
                self.assertEqual(source.read_bytes(),original)
                metrics=json.loads((root/'out/metrics.json').read_text())
                self.assertEqual(metrics['repairAttempts'],1)
                self.assertGreaterEqual(metrics['totalPredictionSeconds'],metrics['predictionSeconds'])
                self.assertTrue((root/'out/accept.json').exists())

    def test_second_invalid_response_escapes_to_session_backoff(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            with patch.object(staging,'_predict_preview_once',side_effect=staging.InvalidProposalError('invalid')) as model:
                with self.assertRaises(staging.InvalidProposalError):
                    staging.predict_preview(root/'source','256',root/'history',root/'out')
            self.assertEqual(model.call_count,2)

    def test_service_render_and_file_errors_are_not_immediately_retried(self):
        errors=[staging.ModelServiceError('HTTP 429',True),staging.ModelServiceError('unauthorized'),
                ValueError('renderer failed'),OSError('file failed'),staging.UnsavedSlideError('save first')]
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            for error in errors:
                with self.subTest(error=error), patch.object(staging,'_predict_preview_once',side_effect=error) as model:
                    with self.assertRaises(type(error)):
                        staging.predict_preview(root/'source','256',root/'history',root/'out')
                    self.assertEqual(model.call_count,1)

    def test_stale_or_stopped_session_does_not_launch_repair(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            for mode in ('stale','stopped','stop-during-check'):
                (root/'stop').unlink(missing_ok=True)
                if mode=='stopped':(root/'stop').touch()
                def check():
                    if mode=='stale':raise staging.StalePrediction()
                    (root/'stop').touch()
                with patch.dict(os.environ,{'PPT_CURSOR_CONTROL_DIRECTORY':str(root)}), \
                     patch.object(staging,'_predict_preview_once',side_effect=staging.InvalidProposalError('invalid')) as model:
                    with self.assertRaises(staging.StalePrediction):
                        staging.predict_preview(root/'source','256',root/'history',root/'out',check_current=check)
                    self.assertEqual(model.call_count,1)

    def test_existing_destination_is_not_removed_or_rewritten(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder);output=root/'out';output.mkdir()
            metrics=output/'metrics.json';metrics.write_text('{"existing":true}')
            with patch.object(staging,'_predict_preview_once',side_effect=[staging.InvalidProposalError('invalid'),'no edit']):
                staging.predict_preview(root/'source','256',root/'history',output)
            self.assertEqual(metrics.read_text(),'{"existing":true}')


if __name__=='__main__':
    unittest.main()
