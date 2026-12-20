//
//  FileManager+Extensions.swift
//  Pock
//
//  Created by Pierluigi Galdi on 10/03/21.
//

import Foundation

extension FileManager {

	func fileExists(at path: String?, directory: Bool) -> Bool {
		guard let path = path else {
			return false
		}
		if !directory {
			return fileExists(atPath: path)
		}
		var directoryExists: ObjCBool = false
		fileExists(atPath: path, isDirectory: &directoryExists)
		return directoryExists.boolValue
	}

}
