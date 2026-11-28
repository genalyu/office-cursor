"""Session-scoped renderer profiles: reuse, isolation, cleanup and failure recovery."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import time
import threading
import unittest
from unittest.mock import patch
from urllib.parse import urlsplit, unquote

spec = importlib.util.spec_from_file_location('staging', Path(__file__).with_name('stage-drawing.py'))
staging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(staging)


class RenderWorkspaceTests(unittest.TestCase):
    def test_baseline_preparation_overlaps_model_and_recovers_from_failure(self):
        source = Path(__file__).resolve().parents[1] / 'Examples/Tab-Demo.pptx'
        state = dict(document=str(source),slideID=256,width=720,height=540,objects=[])
        for fail in (False, True):
            with self.subTest(fail=fail), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                history = root/'history.json'; history.write_text(json.dumps([state]))
                started = threading.Event()
                main_thread = threading.get_ident()
                def export(*args):
                    self.assertNotEqual(threading.get_ident(),main_thread)
                    self.assertIsNotNone(staging._render_workspace.get())
                    started.set()
                    if fail: raise ValueError('speculative export failed')
                def model(*args):
                    self.assertTrue(started.wait(timeout=2))
                    return dict(summary='Insert public image',drawing='',replaceID=None,
                                referenceID='reference-0',placement=dict(x=0,y=0,width=100,height=100))
                def render(source,slide,fragment,output,*args,**kwargs):
                    self.assertEqual(kwargs['baseline_image'] is None, fail)
                    if not fail:self.assertEqual(kwargs['baseline_image'].read_bytes(),b'baseline')
                    output.mkdir(); return True
                with patch.object(staging,'copy_live_geometry',return_value=None), \
                     patch.object(staging,'model_shapes',return_value=[]), \
                     patch.object(staging,'reference_inputs',return_value=([dict(id='reference-0')],[])), \
                     patch.object(staging,'slide_page',return_value=1), \
                     patch.object(staging,'export_page',side_effect=export), \
                     patch.object(staging,'page_png',side_effect=lambda pdf,out:out.write_bytes(b'baseline')), \
                     patch.object(staging,'api_proposal',side_effect=model), \
                     patch.object(staging,'render_pair',side_effect=render):
                    staging.predict_preview(source,'256',history,root/'out',references=[Path('public.png')],
                                            api={'model':'test'},overlap_render=True)
                self.assertTrue((root/'out/metrics.json').exists())

    def test_nested_exports_reuse_profile_but_sessions_are_isolated(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            seen = []
            def renderer(command, timeout):
                profile = Path(unquote(urlsplit(command[1].split('=', 1)[1]).path))
                seen.append(profile)
                self.assertEqual(profile.stat().st_mode & 0o777, 0o700)
                out = Path(command[command.index('--outdir')+1])
                for source in command[command.index('--outdir')+2:]:
                    (out / (Path(source).stem+'.pdf')).write_bytes(b'fixture')
            with patch.object(staging, 'run_renderer', side_effect=renderer):
                with staging.render_workspace(root) as session:
                    first_root = session.root
                    staging.export_page(root, 1, [root/'before.pptx'])
                    with staging.render_workspace(root) as nested:
                        self.assertIs(nested, session)
                        staging.export_page(root, 1, [root/'after.pptx'])
                self.assertFalse(first_root.exists())
                self.assertIsNone(staging._render_workspace.get())
                with staging.render_workspace(root):
                    staging.export_page(root, 1, [root/'again.pptx'])
            self.assertEqual(seen[0], seen[1])
            self.assertNotEqual(seen[1], seen[2])
            self.assertFalse(seen[2].exists())

    def test_failed_export_rotates_profile_and_does_not_poison_next_export(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for failure in ('timeout', 'missing', 'oserror'):
                with self.subTest(failure=failure), staging.render_workspace(root) as session:
                    previous = session.profile
                    effect = (ValueError('页面渲染超时') if failure == 'timeout' else
                              OSError('Cannot start renderer') if failure == 'oserror' else None)
                    with patch.object(staging, 'run_renderer', side_effect=effect), self.assertRaises((ValueError,OSError)):
                        staging.export_page(root, 1, [root/'missing.pptx'])
                    self.assertNotEqual(session.profile, previous)
                    self.assertFalse(previous.exists())
                    def success(command, timeout):
                        self.assertIn(session.profile.as_uri(), command[1])
                        (root/'recovered.pdf').write_bytes(b'recovered')
                    with patch.object(staging, 'run_renderer', side_effect=success):
                        staging.export_page(root, 1, [root/'recovered.pptx'])

    def test_exception_cleans_profile_and_restores_context(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaisesRegex(RuntimeError, 'cancelled'):
                with staging.render_workspace(Path(folder)) as session:
                    owned = session.root
                    raise RuntimeError('cancelled')
            self.assertFalse(owned.exists())
            self.assertIsNone(staging._render_workspace.get())


def benchmark():
    from PIL import Image, ImageChops
    from zipfile import ZipFile
    source = Path(__file__).resolve().parents[1] / 'Examples/Tab-Demo.pptx'
    records = []
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        objects = [dict(id=json.dumps([f'TextBox {i}',1], separators=(',',':')), text=text,
                        x=60+(i-1)*190,y=200,width=145,height=45,rotation=0,fontSize=22)
                   for i,text in enumerate(('Research','Design','Deliver'),1)]
        state=dict(document=str(source),slideID=256,width=720,height=540,objects=objects)
        baseline=root/'baseline.pptx'
        tree=staging.copy_live_geometry(source,'256',state,baseline)
        shape=staging.model_shapes(tree,state)[0]
        proposal=dict(drawing='',replaceID=shape['replaceID'],textEdit=dict(text='Discover',fontSize=None))
        fragment=root/'fragment.xml';fragment.write_text(staging.expand_text_edit(proposal,[shape]))
        with staging.render_workspace(root):
            for index in range(3):
                output=root/f'shared-{index}'
                started=time.monotonic()
                staging.render_pair(baseline,'256',fragment,output,shape['replaceID'],require_visible=True)
                records.append(dict(mode='session-cold' if index==0 else 'session-warm',seconds=round(time.monotonic()-started,3)))
        for index in range(2):
            output=root/f'isolated-{index}'
            started=time.monotonic()
            staging.render_pair(baseline,'256',fragment,output,shape['replaceID'],require_visible=True)
            records.append(dict(mode='isolated',seconds=round(time.monotonic()-started,3)))
        for output in [root/'shared-1',root/'shared-2',root/'isolated-0',root/'isolated-1']:
            for name in ('before.png','after.png','overlay.png'):
                with Image.open(root/'shared-0'/name) as a, Image.open(output/name) as b:
                    assert a.size==b.size, name
                    assert all(high==0 for low,high in ImageChops.difference(a.convert('RGBA'),b.convert('RGBA')).getextrema()), name
            with ZipFile(root/'shared-0/after.pptx') as a, ZipFile(output/'after.pptx') as b:
                assert a.namelist()==b.namelist() and all(a.read(name)==b.read(name) for name in a.namelist())
    print(json.dumps({'samples':records,'identicalPreviewPixelsAndPPTXParts':True},indent=2))


def overlap_benchmark():
    from PIL import Image, ImageChops
    from zipfile import ZipFile
    source = Path(__file__).resolve().parents[1]/'Examples/Tab-Demo.pptx'
    records=[]
    with tempfile.TemporaryDirectory() as folder:
        root=Path(folder)
        state=dict(document=str(source),slideID=256,width=720,height=540,objects=[
            dict(id=json.dumps([f'TextBox {i}',1],separators=(',',':')),text=text,
                 x=60+(i-1)*190,y=200,width=145,height=45,rotation=0,fontSize=22)
            for i,text in enumerate(('Research','Design','Deliver'),1)])
        history=root/'history.json';history.write_text(json.dumps([state]))
        def model(*args):
            time.sleep(2) # Controlled network stand-in; not a real-provider measurement.
            return dict(summary='Update first label',drawing='',replaceID=2,
                        textEdit=dict(text='Discover',fontSize=None))
        for index,overlap in enumerate((False,True,False,True)):
            started=time.monotonic()
            with patch.object(staging,'api_proposal',side_effect=model):
                staging.predict_preview(source,'256',history,root/str(index),api={'model':'test'},
                                        overlap_render=overlap)
            records.append(dict(overlap=overlap,seconds=round(time.monotonic()-started,3),
                                metrics=json.loads((root/str(index)/'metrics.json').read_text())))
        for index in (1,2,3):
            for name in ('before.png','after.png','overlay.png'):
                with Image.open(root/'0'/name) as a,Image.open(root/str(index)/name) as b:
                    assert a.size==b.size
                    assert all(high==0 for low,high in ImageChops.difference(a.convert('RGBA'),b.convert('RGBA')).getextrema())
            with ZipFile(root/'0/after.pptx') as a,ZipFile(root/str(index)/'after.pptx') as b:
                assert a.namelist()==b.namelist() and all(a.read(n)==b.read(n) for n in a.namelist())
    print(json.dumps(dict(simulatedModelSeconds=2,samples=records,identicalPreviewPixelsAndPPTXParts=True),indent=2))


if __name__=='__main__':
    if '--overlap-benchmark' in sys.argv:
        overlap_benchmark()
    elif '--benchmark' in sys.argv:
        benchmark()
    else:
        unittest.main()
