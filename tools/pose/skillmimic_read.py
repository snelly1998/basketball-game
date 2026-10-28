import zipfile, pickle, sys, numpy as np
def load(path):
    z = zipfile.ZipFile(path)
    names = z.namelist()
    pre = names[0].split('/')[0]
    class U(pickle.Unpickler):
        def find_class(self, mod, name):
            if name == '_rebuild_tensor_v2':
                def rb(storage, off, size, stride, *a):
                    arr = storage
                    return np.lib.stride_tricks.as_strided(arr[off:], shape=size, strides=[s*arr.itemsize for s in stride]).copy()
                return rb
            if mod == 'torch' and name.endswith('Storage'):
                return {'FloatStorage':np.float32,'DoubleStorage':np.float64,'LongStorage':np.int64}[name]
            if mod == 'collections' and name == 'OrderedDict':
                import collections; return collections.OrderedDict
            raise Exception(f'blocked {mod}.{name}')
        def persistent_load(self, pid):
            _, dtype, key, loc, n = pid
            if not isinstance(dtype, type): dtype = np.float32
            return np.frombuffer(z.read(f'{pre}/data/{key}'), dtype=dtype)
    return U(z.open(f'{pre}/data.pkl')).load()
if __name__ == '__main__':
    d = load(sys.argv[1]); d = np.asarray(d)
    print(d.shape)
    bp = d[:,165:165+159].reshape(len(d),53,3); ball = d[:,324:327]
    print('pelvis z range', bp[:,0,2].min(), bp[:,0,2].max(), 'head z', bp[:,14,2].max())
    print('root travel', bp[-1,0]-bp[0,0]); print('ball z range', ball[:,2].min(), ball[:,2].max())
