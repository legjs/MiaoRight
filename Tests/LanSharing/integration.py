#!/usr/bin/env python3
"""Dufs integration checks. Binds ONLY 127.0.0.1 and uses disposable files/accounts."""
import base64
import hashlib
import http.client
import json
import os
from pathlib import Path
import select
import socket
import subprocess
import tempfile
import time
import unittest
import uuid

HELPER = Path(os.environ.get('MIAORIGHT_LAN_TEST_HELPER', 'ThirdParty/dufs/source/target/release/dufs')).resolve()

class SharingTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.credentials=[]
        for name in ['reader','uploader','owner']:
            salt=os.urandom(16)
            cls.credentials.append(dict(id=str(uuid.uuid4()),name=name,salt=base64.b64encode(salt).decode(),passwordHash=base64.b64encode(hashlib.pbkdf2_hmac('sha256',b'test-only-password',salt,600000)).decode(),enabled=True))

    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(prefix='MiaoRight-LAN-Test-')
        self.root=Path(self.temp.name)
        self.directory=self.root/'Shared folder';self.directory.mkdir()
        (self.directory/'hello.txt').write_text('hello world')
        (self.directory/'empty.txt').write_bytes(b'')
        self.single=self.root/'one.txt';self.single.write_text('single file')
        self.outside=self.root/'private.txt';self.outside.write_text('private content')
        (self.directory/'escape').symlink_to(self.root,target_is_directory=True)
        self.share_id=str(uuid.uuid4());self.single_id=str(uuid.uuid4())
        grants=[dict(userID=u['id'],read=True,upload=u['name']!='reader',overwrite=u['name']=='owner',delete=u['name']=='owner') for u in self.credentials]
        self.config=dict(bindIP='127.0.0.1',port=0,maxUploadBytes=1024*1024,hostnames=['test.local'],users=self.credentials,shares=[dict(id=self.share_id,name='Shared',path=str(self.directory),enabled=True,grants=grants),dict(id=self.single_id,name='One',path=str(self.single),enabled=True,grants=[grants[0]])])
        self.start()
        self.addCleanup(self.cleanup)

    def start(self):
        self.process=subprocess.Popen([str(HELPER),'--miaoright'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
        self.process.stdin.write(json.dumps(self.config)+'\n');self.process.stdin.flush()
        ready,_,_=select.select([self.process.stdout],[],[],10)
        if not ready:
            self.process.kill();raise RuntimeError('Helper did not become ready')
        line=self.process.stdout.readline()
        if not line:raise RuntimeError(self.process.stderr.read())
        self.port=json.loads(line)['ready']
        self.base=f'/s/{self.share_id}/'

    def stop(self):
        self.process.stdin.close()
        self.process.wait(timeout=5)
        self.process.stdout.close();self.process.stderr.close()

    def cleanup(self):
        if self.process.poll() is None:self.stop()
        self.temp.cleanup()

    def request(self,method,path,body=None,cookie=None,headers=None):
        connection=http.client.HTTPConnection('127.0.0.1',self.port,timeout=10)
        headers=dict(headers or {})
        if cookie:headers['Cookie']=cookie
        connection.request(method,path,body=body,headers=headers)
        response=connection.getresponse(); result=response.status,dict(response.getheaders()),response.read()
        connection.close();return result

    def login(self,name):
        status,headers,_=self.request('POST','/api/login',json.dumps(dict(username=name,password='test-only-password')),headers={'Content-Type':'application/json'})
        self.assertEqual(status,200)
        return headers['set-cookie'].split(';')[0]

    def test_authentication_and_per_user_share_visibility(self):
        self.assertEqual(self.request('GET','/api/shares')[0],401)
        self.assertEqual(self.request('POST','/api/login','{"username":"reader","password":"wrong"}')[0],401)
        reader=self.login('reader');uploader=self.login('uploader')
        self.assertEqual(len(json.loads(self.request('GET','/api/shares',cookie=reader)[2])),2)
        self.assertEqual(len(json.loads(self.request('GET','/api/shares',cookie=uploader)[2])),1)
        self.assertEqual(self.request('GET',f'/s/{self.single_id}/',cookie=uploader)[0],404)

    def test_listing_download_range_and_single_file_isolation(self):
        reader=self.login('reader')
        status,_,body=self.request('GET',self.base+'?json',cookie=reader)
        self.assertEqual(status,200);self.assertIn('hello.txt',[p['name'] for p in json.loads(body)['paths']])
        status,headers,body=self.request('GET',self.base+'hello.txt',cookie=reader,headers={'Range':'bytes=0-4'})
        self.assertEqual(status,206);self.assertEqual(body,b'hello');self.assertTrue(headers['content-disposition'].startswith('inline'))
        self.assertEqual(self.request('GET',f'/s/{self.single_id}/',cookie=reader)[2],b'single file')
        self.assertEqual(self.request('GET',f'/s/{self.single_id}/private.txt',cookie=reader)[0],404)

    def test_read_only_cannot_upload_create_or_delete(self):
        reader=self.login('reader')
        for method,path,body in [('PUT','new.txt',b'bad'),('MKCOL','new-folder',None),('DELETE','hello.txt',None),('MOVE','hello.txt',None)]:
            self.assertEqual(self.request(method,self.base+path,body,cookie=reader)[0],403)
        self.assertEqual((self.directory/'hello.txt').read_text(),'hello world')

    def test_upload_new_files_folders_without_overwrite_or_delete(self):
        uploader=self.login('uploader')
        self.assertEqual(self.request('MKCOL',self.base+'new',cookie=uploader)[0],201)
        self.assertEqual(self.request('PUT',self.base+'new/child/data.txt',b'uploaded',cookie=uploader)[0],201)
        self.assertEqual((self.directory/'new/child/data.txt').read_bytes(),b'uploaded')
        for name in ['hello.txt','empty.txt']:
            self.assertEqual(self.request('PUT',self.base+name,b'overwrite',cookie=uploader)[0],409)
        self.assertEqual(self.request('DELETE',self.base+'hello.txt',cookie=uploader)[0],403)
        self.assertEqual((self.directory/'empty.txt').read_bytes(),b'')

    def test_independent_delete_and_overwrite_grants(self):
        owner=self.login('owner')
        self.assertEqual(self.request('PUT',self.base+'hello.txt',b'changed',cookie=owner)[0],201)
        self.assertEqual((self.directory/'hello.txt').read_bytes(),b'changed')
        self.assertEqual(self.request('DELETE',self.base+'hello.txt',cookie=owner)[0],204)
        self.assertEqual(self.request('DELETE',self.base,cookie=owner)[0],403)
        # Delete permission does not imply upload, and vice versa.
        self.stop();self.config['shares'][0]['grants'][2]['upload']=False;self.config['shares'][0]['grants'][2]['overwrite']=False;self.start()
        owner=self.login('owner')
        self.assertEqual(self.request('PUT',self.base+'new.txt',b'bad',cookie=owner)[0],403)
        self.assertEqual(self.request('DELETE',self.base+'empty.txt',cookie=owner)[0],204)

    def test_safe_types_open_inline_and_scripts_stay_attachments(self):
        owner=self.login('owner')
        for name in ['doc.pdf','pic.png','notes.txt','clip.mp4']:
            (self.directory/name).write_bytes(b'preview')
        for name in ['run.sh','page.html','vector.svg']:
            (self.directory/name).write_bytes(b'not previewed')
        for name in ['doc.pdf','pic.png','notes.txt','clip.mp4']:
            status,headers,_=self.request('GET',self.base+name,cookie=owner)
            self.assertEqual(status,200)
            self.assertTrue(headers['content-disposition'].startswith('inline'),name)
            if name=='notes.txt': self.assertEqual(headers.get('content-security-policy'),'sandbox')
        for name in ['run.sh','page.html','vector.svg']:
            status,headers,_=self.request('GET',self.base+name,cookie=owner)
            self.assertEqual(status,200)
            self.assertTrue(headers['content-disposition'].startswith('attachment'),name)

    def test_path_traversal_symlink_and_private_temp_rejected(self):
        owner=self.login('owner')
        for path in ['%2e%2e/private.txt','%2fprivate.txt','%5cprivate.txt','.miaoright-upload-hidden']:
            self.assertEqual(self.request('GET',self.base+path,cookie=owner)[0],400)
        self.assertEqual(self.request('GET',self.base+'escape/private.txt',cookie=owner)[0],404)
        self.assertNotEqual(self.request('PUT',self.base+'escape/private.txt',b'bad',cookie=owner)[0],201)
        self.assertEqual(self.outside.read_text(),'private content')

    def test_limits_failed_upload_cleanup_and_cookie_security(self):
        uploader=self.login('uploader')
        self.assertEqual(self.request('PUT',self.base+'huge.txt',b'',cookie=uploader,headers={'Content-Length':str(1024*1024+1)})[0],413)
        self.assertFalse((self.directory/'huge.txt').exists())
        connection=socket.create_connection(('127.0.0.1',self.port))
        connection.sendall(f'PUT {self.base}broken.txt HTTP/1.1\r\nHost: 127.0.0.1:{self.port}\r\nCookie: {uploader}\r\nContent-Length: 500\r\n\r\npartial'.encode())
        connection.close();time.sleep(.15)
        self.assertFalse((self.directory/'broken.txt').exists())
        self.assertFalse(list(self.directory.glob('.miaoright-upload-*')))
        _,headers,_=self.request('POST','/api/login',json.dumps(dict(username='reader',password='test-only-password')))
        self.assertIn('HttpOnly',headers['set-cookie']);self.assertIn('SameSite=Strict',headers['set-cookie'])

    def test_origin_host_logout_and_restart_invalidate_sessions(self):
        reader=self.login('reader')
        self.assertEqual(self.request('GET','/api/shares',cookie=reader,headers={'Host':'evil.example'})[0],403)
        self.assertEqual(self.request('GET','/api/shares',cookie=reader,headers={'Origin':'http://evil.example'})[0],403)
        self.assertEqual(self.request('GET','/api/shares',cookie=reader,headers={'Host':f'test.local:{self.port}'})[0],200)
        self.assertEqual(self.request('GET','/api/shares',cookie=reader,headers={'Origin':f'http://test.local:{self.port}'})[0],200)
        self.assertEqual(self.request('POST','/api/logout',cookie=reader)[0],200)
        self.assertEqual(self.request('GET','/api/shares',cookie=reader)[0],401)
        reader=self.login('reader');self.stop();self.start()
        self.assertEqual(self.request('GET','/api/shares',cookie=reader)[0],401)

    def test_anonymous_access_needs_no_account_and_grants_are_explicit(self):
        self.stop()
        guest=dict(userID='00000000-0000-0000-0000-000000000000',read=True,upload=False,overwrite=False,delete=False)
        self.config['shares'][0]['grants']=[guest]
        self.start()
        status,headers,body=self.request('GET','/api/shares')
        self.assertEqual(status,200);self.assertEqual(headers['x-miaoright-user'],'anonymous')
        self.assertEqual(len(json.loads(body)),1)
        self.assertEqual(self.request('GET',self.base+'hello.txt')[2],b'hello world')
        self.assertEqual(self.request('GET',f'/s/{self.single_id}/')[0],404)
        self.assertEqual(self.request('PUT',self.base+'new.txt',b'bad')[0],403)
        self.assertEqual(self.request('DELETE',self.base+'hello.txt')[0],403)
        self.stop();self.config['shares'][0]['grants'][0]['upload']=True;self.start()
        self.assertEqual(self.request('PUT',self.base+'new.txt',b'guest upload')[0],201)
        self.assertEqual(self.request('PUT',self.base+'hello.txt',b'bad')[0],409)
        self.assertEqual(self.request('DELETE',self.base+'hello.txt')[0],403)

    def test_empty_service_starts_without_shares_or_users(self):
        self.stop()
        self.config['users'] = []
        self.config['shares'] = []
        self.start()
        self.assertEqual(self.request('GET', '/')[0], 200)
        status, _, body = self.request('GET', '/api/shares')
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), [])
        self.assertNotEqual(self.request('GET', self.base + 'hello.txt')[0], 200)

    def test_guest_grant_applies_only_to_its_own_item(self):
        self.stop()
        guest=dict(userID='00000000-0000-0000-0000-000000000000',read=True,upload=True,overwrite=False,delete=False)
        reader_grant=next(g for g in self.config['shares'][0]['grants'] if g['userID']==self.credentials[0]['id'])
        self.config['shares'][0]['grants']=[reader_grant,guest]
        self.start()
        status,headers,body=self.request('GET','/api/shares')
        self.assertEqual(status,200)
        self.assertEqual(headers['x-miaoright-anonymous-enabled'],'true')
        self.assertEqual([share['id'] for share in json.loads(body)],[self.share_id])
        self.assertEqual(self.request('GET',f'/s/{self.single_id}/')[0],404)
        self.assertEqual(self.request('PUT',self.base+'guest.txt',b'guest')[0],201)
        reader=self.login('reader')
        self.assertEqual(len(json.loads(self.request('GET','/api/shares',cookie=reader)[2])),2)
        self.assertEqual(self.request('GET',f'/s/{self.single_id}/',cookie=reader)[0],200)

    def test_items_without_guest_grant_still_require_login(self):
        self.assertEqual(self.request('GET','/api/shares')[0],401)
        self.assertEqual(self.request('GET',self.base+'hello.txt')[0],404)

    def test_user_password_reset_and_disable_apply_after_configuration_reload(self):
        old_cookie = self.login('reader')
        self.stop()
        self.config['users'] = [dict(user) for user in self.credentials]
        reader = self.config['users'][0]
        new_password = 'replacement-test-password'
        reader['passwordHash'] = base64.b64encode(hashlib.pbkdf2_hmac(
            'sha256', new_password.encode(), base64.b64decode(reader['salt']), 600000
        )).decode()
        self.start()
        self.assertEqual(self.request('GET', '/api/shares', cookie=old_cookie)[0], 401)
        self.assertEqual(self.request('POST', '/api/login', json.dumps(
            dict(username='reader', password='test-only-password')
        ))[0], 401)
        payload = json.dumps(dict(username='reader', password=new_password))
        status, headers, _ = self.request('POST', '/api/login', payload)
        self.assertEqual(status, 200)
        cookie = headers['set-cookie'].split(';')[0]
        self.assertEqual(self.request('GET', self.base + 'hello.txt', cookie=cookie)[0], 200)
        self.stop()
        reader['enabled'] = False
        self.start()
        self.assertEqual(self.request('POST', '/api/login', payload)[0], 401)
        self.assertEqual(self.request('GET', self.base + 'hello.txt', cookie=cookie)[0], 404)

    def test_original_folder_replaced_is_not_silently_shared(self):
        reader=self.login('reader')
        self.directory.rename(self.root/'Old')
        self.directory.mkdir();(self.directory/'secret.txt').write_text('do not share')
        self.assertEqual(self.request('GET',self.base+'?json',cookie=reader)[0],410)

if __name__=='__main__':unittest.main(verbosity=2)
