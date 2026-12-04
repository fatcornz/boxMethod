import unittest
from ground_station.monitor import decode

class DecoderTests(unittest.TestCase):
    def test_voltage_and_status(self):
        self.assertEqual(decode(b'V1,3C000,5,12\n'),
                         dict(code=245760, volts=48.0, ready=True, fault=False, fresh=True))
        self.assertEqual(decode(b'V1,3E800,5,1C\n')['volts'], 50.0)
        self.assertFalse(decode(b'V1,3E800,1,18\n')['fresh'])
        self.assertTrue(decode(b'V1,3E800,2,1B\n')['fault'])
        self.assertFalse(decode(b'V1,00000,0,67\n')['ready'])

    def test_corruption_and_format(self):
        for packet in [b'V1,3C001,5,12\n', b'garbage\n', b'V1,3C000,5,12',
                       b'V2,3C000,5,12\n', b'V1,3C000,F,12\n']:
            with self.subTest(packet=packet), self.assertRaises(ValueError):
                decode(packet)

    def test_range(self):
        data=b'V1,FFFFF,5'
        checksum=0
        for b in data: checksum ^= b
        with self.assertRaises(ValueError):
            decode(data+f',{checksum:02X}\n'.encode())
